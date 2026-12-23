"""Running a page's own process so that it can always be ended (#760).

:func:`subprocess.run` waits until the process ends or its timeout passes.
A read must also end when nobody waits for it any more, so :func:`run`
asks ``spent`` a few times a second, from a thread beside the one that hands
over the input and collects the output, and kills the process when it says so.
"""

import subprocess
import threading
from collections.abc import Callable, Mapping, Sequence
from typing import Any, Final

POLL_SECONDS: Final = 0.25
"""How often a running process is checked against ``spent``."""


def run(
    arguments: Sequence[str],
    *,
    input: bytes,  # noqa: A002 - subprocess.run's own name
    timeout: float,
    env: Mapping[str, str],
    spent: Callable[[], bool] = lambda: False,
    **_: Any,
) -> subprocess.CompletedProcess[bytes]:
    """``arguments`` run with ``input`` on its standard input; its output,
    its errors dropped. Kills it and raises :class:`subprocess.TimeoutExpired`
    (whose ``output`` is what it wrote until then) once ``timeout`` seconds
    have passed or ``spent()`` is true. Takes :func:`subprocess.run`'s other
    arguments and ignores them, so it can stand in its place."""
    ended = threading.Event()
    stopped = threading.Event()
    with subprocess.Popen(
        list(arguments),
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        env=dict(env),
    ) as process:

        def watch() -> None:
            while not ended.wait(POLL_SECONDS):
                if spent():
                    stopped.set()
                    process.kill()
                    return

        watcher = threading.Thread(target=watch, daemon=True)
        watcher.start()
        try:
            # One call with the whole input. Called again after a timeout,
            # Python 3.12's communicate never writes what was still to be
            # written, so a process that took longer than the poll to start
            # reading waited for the rest of its file until it was killed.
            try:
                output, _errors = process.communicate(input, timeout=timeout)
            except subprocess.TimeoutExpired:
                process.kill()
                output, _errors = process.communicate()
                stopped.set()
            if stopped.is_set():
                raise subprocess.TimeoutExpired(list(arguments), timeout, output=output)
            return subprocess.CompletedProcess(
                list(arguments), process.returncode, output, b""
            )
        except BaseException:
            process.kill()
            raise
        finally:
            ended.set()
            watcher.join()
