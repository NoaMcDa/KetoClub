"""Time one Surya page on the CPU build of llama.cpp (#562).

A person-run measurement: for each thread count it starts ``llama-server``
on 127.0.0.1 with that many threads, sends the one full-page request the
``surya-up`` reader of ``tools/ocr_read.py`` sends for a page, and writes
numbers only: seconds, token counts, the server's peak memory, and how busy
the rest of the machine was. The reply's text is read and thrown away;
nothing but numbers is printed or written, and nothing leaves the machine.
The server is stopped after every run, so every run is a cold one (no
prompt cache) and has its own memory peak.

Run it with an interpreter that has ``surya-ocr``, ``Pillow`` and
``pypdfium2`` (the scratch venv ``ocr_read.py`` uses for Surya, not the
backend's)::

    python backend/tools/surya_cpu_bench.py --server llama_cpu/llama-server \\
        --model surya-2.5-Q8_0.gguf --mmproj surya-2.5-mmproj.gguf \\
        --units units.json --only he_emek_photo \\
        --threads 1,2,4 --repeats 2 --out bench.json

``--max-tokens`` caps the reply (Surya's own cap, 12288, by default). A
short capped run still measures the two speeds a page's time is made of,
the image and the tokens written a second, so a page's time can be
estimated as ``image seconds + output tokens / tokens a second``.

Another llama.cpp reader is timed the same way by naming its prompt:
``--prompt "<its own OCR prompt>"`` sends the page fitted to ``--long-side``
pixels with that text, greedy, as the photo bake-off did, instead of Surya's
request; add the server flags the reader needs with ``--server-arg``.

``--threads`` sets ``llama-server``'s ``--threads`` and ``--threads-batch``;
the process is not pinned, so a desktop run is a stand-in for a small host,
not a measurement of one. ``cores_used`` (the server's CPU seconds over the
request's wall seconds) says whether it got its threads, and
``other_busy_cores`` what else the machine was running meanwhile. On a
shared machine ``--quiet-below 3`` holds each run back until fewer than
three logical processors are busy (for at most ``--quiet-wait`` seconds).
When the machine never goes quiet, ``--high-priority`` (Windows only) runs
``llama-server`` in the high priority class, so its threads are scheduled
ahead of the other work; they still share physical cores with it, which is
much what a cloud vCPU does.

Nothing here is imported by the server and no test runs it.
"""

import argparse
import base64
import importlib
import io
import json
import os
import subprocess
import sys
import time
import urllib.error
import urllib.request
from collections.abc import Sequence
from pathlib import Path
from typing import Any, Final

ALIAS: Final = "datalab-to/surya-ocr-2.5"
"""The model name ``surya-ocr`` asks an external server for."""
FULL_PAGE_PROMPT: Final = "high_accuracy_bbox"
"""Surya's prompt type for a whole page (``PROMPT_MAPPING``'s key)."""
FULL_PAGE_MAX_TOKENS: Final = 12288
"""Surya's ``SURYA_MAX_TOKENS_FULL_PAGE``."""
CONTEXT: Final = 16384
"""The context ``ocr_read.py``'s notes start ``llama-server`` with."""

# --- what the operating system says about a process and the machine ----------

if sys.platform == "win32":
    import ctypes
    from ctypes import wintypes

    class _Counters(ctypes.Structure):
        _fields_ = [
            ("cb", wintypes.DWORD),
            ("PageFaultCount", wintypes.DWORD),
            ("PeakWorkingSetSize", ctypes.c_size_t),
            ("WorkingSetSize", ctypes.c_size_t),
            ("QuotaPeakPagedPoolUsage", ctypes.c_size_t),
            ("QuotaPagedPoolUsage", ctypes.c_size_t),
            ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t),
            ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
            ("PagefileUsage", ctypes.c_size_t),
            ("PeakPagefileUsage", ctypes.c_size_t),
        ]

    _K32: Final = ctypes.WinDLL("kernel32", use_last_error=True)
    _K32.OpenProcess.restype = wintypes.HANDLE
    _K32.OpenProcess.argtypes = [wintypes.DWORD, wintypes.BOOL, wintypes.DWORD]
    _K32.CloseHandle.argtypes = [wintypes.HANDLE]
    _K32.K32GetProcessMemoryInfo.argtypes = [
        wintypes.HANDLE,
        ctypes.POINTER(_Counters),
        wintypes.DWORD,
    ]
    _K32.GetProcessTimes.argtypes = [wintypes.HANDLE] + [
        ctypes.POINTER(wintypes.FILETIME)
    ] * 4
    _K32.GetSystemTimes.argtypes = [ctypes.POINTER(wintypes.FILETIME)] * 3

    def _seconds(ft: "wintypes.FILETIME") -> float:
        return ((ft.dwHighDateTime << 32) | ft.dwLowDateTime) / 1e7

    def _open(pid: int) -> Any:
        handle = _K32.OpenProcess(0x1000, False, pid)  # QUERY_LIMITED_INFORMATION
        if not handle:
            raise OSError(f"cannot open process {pid}")
        return handle

    def process_memory(pid: int) -> dict[str, int]:
        """``rss``, ``peak_rss`` (peak working set) and ``peak_commit`` (peak
        private bytes) of ``pid``, in bytes."""
        counters = _Counters()
        counters.cb = ctypes.sizeof(counters)
        handle = _open(pid)
        try:
            _K32.K32GetProcessMemoryInfo(handle, ctypes.byref(counters), counters.cb)
        finally:
            _K32.CloseHandle(handle)
        return {
            "rss": int(counters.WorkingSetSize),
            "peak_rss": int(counters.PeakWorkingSetSize),
            "peak_commit": int(counters.PeakPagefileUsage),
        }

    def process_cpu_seconds(pid: int) -> float:
        """The CPU seconds (user and kernel) ``pid`` has used so far."""
        times = [wintypes.FILETIME() for _ in range(4)]
        handle = _open(pid)
        try:
            _K32.GetProcessTimes(handle, *[ctypes.byref(t) for t in times])
        finally:
            _K32.CloseHandle(handle)
        return _seconds(times[2]) + _seconds(times[3])

    def system_busy_seconds() -> float:
        """The busy CPU seconds of the whole machine since it started, summed
        over its logical processors."""
        idle, kernel, user = (wintypes.FILETIME() for _ in range(3))
        _K32.GetSystemTimes(
            ctypes.byref(idle), ctypes.byref(kernel), ctypes.byref(user)
        )
        # the kernel time includes the idle time
        return _seconds(kernel) + _seconds(user) - _seconds(idle)

else:

    def _status_kb(pid: int, key: str) -> int:
        for line in Path(f"/proc/{pid}/status").read_text().splitlines():
            if line.startswith(key + ":"):
                return int(line.split()[1]) * 1024
        return 0

    def process_memory(pid: int) -> dict[str, int]:
        """``rss``, ``peak_rss`` (``VmHWM``) and ``peak_commit`` (``VmPeak``,
        the peak virtual size) of ``pid``, in bytes."""
        return {
            "rss": _status_kb(pid, "VmRSS"),
            "peak_rss": _status_kb(pid, "VmHWM"),
            "peak_commit": _status_kb(pid, "VmPeak"),
        }

    def process_cpu_seconds(pid: int) -> float:
        """The CPU seconds (user and kernel) ``pid`` has used so far."""
        stat = Path(f"/proc/{pid}/stat").read_text()
        fields = stat.rsplit(")", 1)[1].split()
        ticks = int(fields[11]) + int(fields[12])
        return ticks / os.sysconf("SC_CLK_TCK")

    def system_busy_seconds() -> float:
        """The busy CPU seconds of the whole machine since it started, summed
        over its logical processors."""
        values = [
            int(v) for v in Path("/proc/stat").read_text().split("\n")[0].split()[1:]
        ]
        idle = values[3] + (values[4] if len(values) > 4 else 0)
        return (sum(values) - idle) / os.sysconf("SC_CLK_TCK")


def busy_cores(seconds: float) -> float:
    """How many logical processors the whole machine kept busy over the
    next ``seconds``."""
    before = system_busy_seconds()
    time.sleep(seconds)
    return (system_busy_seconds() - before) / seconds


# --- the request ---------------------------------------------------------------


def _module(name: str) -> Any:
    return importlib.import_module(name)


def source_image(units: Path, only: str, dpi: int) -> Any:
    """The page of the unit ``only`` of the manifest, as ``ocr_read.py``
    reads it: a PDF's first listed page rendered at ``dpi``, or the image
    upright."""
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    reader = _module("ocr_read")
    unit = next(u for u in reader.read_units(units) if u.id == only)
    if unit.is_pdf:
        return reader._render(unit.path, (unit.pages or (1,))[0], dpi)
    return reader._upright(unit.path)


def surya_image(image: Any, up: bool) -> Any:
    """The page ``surya-up`` (or ``surya``, without ``up``) sends: scaled
    up as ``ocr_read.py``'s ``up`` does, then fitted by Surya's own
    ``scale_to_fit``."""
    if up:
        image = _module("ocr_read").upscaled(image)
    return _module("surya.inference.util").scale_to_fit(image)


def fitted(image: Any, long_side: int, max_up: float) -> Any:
    """``image`` scaled (Lanczos) so its long side is ``long_side`` pixels,
    up by at most ``max_up``: how the photo bake-off sized a page for a
    vision-language model."""
    scale = min(long_side / max(image.size), max_up)
    if abs(scale - 1.0) < 0.01:
        return image
    size = (max(1, round(image.size[0] * scale)), max(1, round(image.size[1] * scale)))
    return image.resize(size, _module("PIL.Image").LANCZOS)


def request_body(image: Any, max_tokens: int, prompt: str | None) -> bytes:
    """The chat completion for one page: the one ``surya-ocr`` sends for a
    whole page, or, with ``prompt``, the bake-off's greedy request."""
    png = io.BytesIO()
    image.save(png, format="PNG", compress_level=1)
    url = "data:image/png;base64," + base64.b64encode(png.getvalue()).decode("ascii")
    body: dict[str, Any] = {"max_tokens": max_tokens, "cache_prompt": False}
    if prompt is None:
        prompt = _module("surya.inference.prompts").PROMPT_MAPPING[FULL_PAGE_PROMPT]
        body |= {"model": ALIAS, "temperature": 0.0, "top_p": 0.1, "logprobs": True}
    else:
        body |= {
            "temperature": 0,
            "top_k": 1,
            "seed": 1,
            "chat_template_kwargs": {"enable_thinking": False},
        }
    content = [
        {"type": "image_url", "image_url": {"url": url}},
        {"type": "text", "text": prompt},
    ]
    body["messages"] = [{"role": "user", "content": content}]
    return json.dumps(body).encode("utf-8")


def _get_ok(url: str) -> bool:
    try:
        with urllib.request.urlopen(url, timeout=2) as reply:
            return bool(reply.status == 200)
    except (urllib.error.URLError, OSError):
        return False


def one_run(
    a: argparse.Namespace, threads: int, body: bytes, log: Any
) -> dict[str, Any]:
    """One cold run at ``threads``: start the server, send the page, read
    the numbers, stop the server."""
    base = f"http://127.0.0.1:{a.port}"
    command = [
        str(a.server),
        "-m",
        str(a.model),
        "--mmproj",
        str(a.mmproj),
        "--jinja",
        "--special",
        "--ctx-size",
        str(a.ctx),
        "--parallel",
        "1",
        "--threads",
        str(threads),
        "--threads-batch",
        str(threads),
        "--alias",
        ALIAS,
        "--host",
        "127.0.0.1",
        "--port",
        str(a.port),
        *a.server_arg,
    ]
    idle_busy = busy_cores(a.settle)
    waiting_since = time.perf_counter()
    while (
        a.quiet_below is not None
        and idle_busy >= a.quiet_below
        and time.perf_counter() - waiting_since < a.quiet_wait
    ):
        idle_busy = busy_cores(a.settle)
    flags = 0
    if sys.platform == "win32" and a.high_priority:
        flags = subprocess.HIGH_PRIORITY_CLASS
    started = time.perf_counter()
    server = subprocess.Popen(
        command, stdout=log, stderr=subprocess.STDOUT, creationflags=flags
    )
    try:
        while not _get_ok(base + "/health"):
            if server.poll() is not None:
                raise RuntimeError("llama-server stopped before it was ready")
            if time.perf_counter() - started > a.startup_timeout:
                raise RuntimeError("llama-server was not ready in time")
            time.sleep(0.5)
        load_seconds = time.perf_counter() - started
        loaded = process_memory(server.pid)

        cpu_before = process_cpu_seconds(server.pid)
        busy_before = system_busy_seconds()
        sent = time.perf_counter()
        request = urllib.request.Request(
            base + "/v1/chat/completions",
            data=body,
            headers={"Content-Type": "application/json"},
        )
        with urllib.request.urlopen(request, timeout=a.timeout) as reply:
            answer = json.loads(reply.read().decode("utf-8"))
        wall = time.perf_counter() - sent
        server_cpu = process_cpu_seconds(server.pid) - cpu_before
        machine_busy = system_busy_seconds() - busy_before
        peak = process_memory(server.pid)
    finally:
        server.terminate()
        try:
            server.wait(timeout=30)
        except subprocess.TimeoutExpired:
            server.kill()
            server.wait()

    timings = answer.get("timings") or {}
    usage = answer.get("usage") or {}
    choice = (answer.get("choices") or [{}])[0]
    image_seconds = float(timings.get("prompt_ms", 0.0)) / 1000
    write_seconds = float(timings.get("predicted_ms", 0.0)) / 1000
    written = int(timings.get("predicted_n", usage.get("completion_tokens", 0)))
    return {
        "unit": a.only,
        "threads": threads,
        "max_tokens": a.max_tokens,
        "finish_reason": choice.get("finish_reason"),
        "wall_seconds": round(wall, 1),
        "image_seconds": round(image_seconds, 1),
        "prompt_tokens": int(timings.get("prompt_n", usage.get("prompt_tokens", 0))),
        "write_seconds": round(write_seconds, 1),
        "output_tokens": written,
        "tokens_per_second": round(written / write_seconds, 2) if write_seconds else 0,
        "load_seconds": round(load_seconds, 1),
        "rss_loaded_mib": round(loaded["rss"] / 2**20),
        "peak_rss_mib": round(peak["peak_rss"] / 2**20),
        "peak_commit_mib": round(peak["peak_commit"] / 2**20),
        "cores_used": round(server_cpu / wall, 2),
        "other_busy_cores": round((machine_busy - server_cpu) / wall, 2),
        "busy_cores_before": round(idle_busy, 2),
        "high_priority": bool(flags),
        "logical_processors": os.cpu_count(),
    }


def main(argv: Sequence[str] | None = None) -> int:
    """Run the benchmark; 0 on success."""
    parser = argparse.ArgumentParser(description=(__doc__ or "").split("\n", 1)[0])
    parser.add_argument("--server", type=Path, required=True, help="llama-server")
    parser.add_argument("--model", type=Path, required=True)
    parser.add_argument("--mmproj", type=Path, required=True)
    parser.add_argument("--units", type=Path, required=True, help="the manifest")
    parser.add_argument("--only", required=True, help="one menu id of the manifest")
    parser.add_argument("--threads", default="1,2,4", help="comma list")
    parser.add_argument("--repeats", type=int, default=2)
    parser.add_argument("--max-tokens", type=int, default=FULL_PAGE_MAX_TOKENS)
    parser.add_argument("--as-given", action="store_true", help="do not scale up")
    parser.add_argument("--prompt", help="another reader's prompt (not Surya's)")
    parser.add_argument("--long-side", type=int, default=1600, help="with --prompt")
    parser.add_argument("--max-up", type=float, default=4.0, help="with --prompt")
    parser.add_argument("--ctx", type=int, default=CONTEXT)
    parser.add_argument(
        "--server-arg",
        action="append",
        default=[],
        help="one more llama-server argument; repeatable (use --server-arg=-x)",
    )
    parser.add_argument("--dpi", type=int, default=300)
    parser.add_argument("--port", type=int, default=8095)
    parser.add_argument("--timeout", type=float, default=7200.0)
    parser.add_argument("--startup-timeout", type=float, default=300.0)
    parser.add_argument(
        "--settle", type=float, default=10.0, help="seconds of load sampling first"
    )
    parser.add_argument(
        "--quiet-below",
        type=float,
        help="start a run only once fewer logical processors than this are busy",
    )
    parser.add_argument(
        "--quiet-wait", type=float, default=1800.0, help="seconds to wait for that"
    )
    parser.add_argument(
        "--high-priority",
        action="store_true",
        help="Windows: run llama-server above the other work on the machine",
    )
    parser.add_argument("--out", type=Path, help="append the runs to this JSON file")
    parser.add_argument("--server-log", type=Path, help="llama-server's own log")
    a = parser.parse_args(argv)

    image = source_image(a.units, a.only, a.dpi)
    if a.prompt is None:
        image = surya_image(image, not a.as_given)
    else:
        image = fitted(image, a.long_side, a.max_up)
    body = request_body(image, a.max_tokens, a.prompt)
    runs: list[dict[str, Any]] = (
        json.loads(a.out.read_text(encoding="utf-8"))
        if a.out and a.out.is_file()
        else []
    )
    for threads in [int(t) for t in a.threads.split(",") if t.strip()]:
        for _ in range(a.repeats):
            with (
                open(a.server_log, "ab")
                if a.server_log
                else open(os.devnull, "wb") as log
            ):
                run = one_run(a, threads, body, log)
            run["image_size"] = list(image.size)
            runs.append(run)
            print(json.dumps(run), flush=True)
            if a.out:
                a.out.write_text(json.dumps(runs, indent=1), encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main())
