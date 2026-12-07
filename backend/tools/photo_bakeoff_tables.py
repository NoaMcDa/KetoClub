"""Markdown tables of the photo reader bake-off from its score reports (#572).

A person-run tool. It rebuilds the result tables of
``docs/OCR_PHOTO_BAKEOFF.md`` from the files a bake-off run leaves, and reads
nothing else: every path is an argument, and no photo, truth file or dish text
is opened, only the numbers in the two score reports and in each reader's
``_run.json`` and page files (for the loop count).

The folder given as ``--root`` holds the run, laid out as the bake-off left it::

    <root>/out/scores_photos.json   scores on the owner's photos
    <root>/out/scores_505.json      scores on #505's units
    <root>/out/cpu.json             optional: CPU estimates per reader
    <root>/out/photos/<reader>/     each reader's output (loops, peak VRAM)
    <root>/out/505/<reader>/        the same for #505's units
    <root>/harness/models.json      each model's files and licence
    <root>/models/<dir>/            the weights (sizes only)
    <root>/logs/surya_vram.txt      optional: Surya's VRAM samples

Run it from ``backend/``::

    uv run python tools/photo_bakeoff_tables.py --root <run folder> > tables.md

Nothing here calls a network, a model or a key.
"""

import argparse
import json
import sys
from pathlib import Path
from typing import Any, Final

Report = dict[str, Any]

# Tesseract: measured on one core in #505 (docs/OCR_RESEARCH.md); Surya:
# #505's idle 8-thread CPU runs (199 s for a 13-dish page, 487 s for a 36-dish
# page).
FIXED_CPU: Final[dict[str, str]] = {
    "served": "2-4 (1 core)",
    "tess-fast-heb+eng-psm3-up": "2-4 (1 core)",
    "tess-fast-heb+eng-psm3-up-rows": "2-4 (1 core)",
    "tess-best-heb+eng-psm3-up": "3-6 (1 core)",
    "tess-best-heb+eng-psm3-up-rows": "3-6 (1 core)",
    "surya": "200-490 (#505)",
    "surya-up": "200-490 (#505)",
}

# reader -> (label, licence, install size)
KNOWN: Final[dict[str, tuple[str, str, str]]] = {
    "served": (
        "KetoClub served reader (/v1/scan: Tesseract fast heb+eng, rows, "
        "text layer for PDFs)",
        "Apache-2.0",
        "Tesseract 5 + tessdata_fast heb+eng about 60 MB",
    ),
    "tess-fast-heb+eng-psm3-up": (
        "Tesseract 5, tessdata_fast, scaled up",
        "Apache-2.0",
        "about 60 MB",
    ),
    "tess-fast-heb+eng-psm3-up-rows": (
        "Tesseract 5, tessdata_fast, scaled up, price rows",
        "Apache-2.0",
        "about 60 MB",
    ),
    "tess-best-heb+eng-psm3-up": (
        "Tesseract 5, tessdata_best, scaled up",
        "Apache-2.0",
        "about 90 MB",
    ),
    "tess-best-heb+eng-psm3-up-rows": (
        "Tesseract 5, tessdata_best, scaled up, price rows",
        "Apache-2.0",
        "about 90 MB",
    ),
    "surya": (
        "Surya 2.5 (Q8_0 GGUF), image as given",
        "OpenRAIL-M modified ($2M cap)",
        "836 MB weights + 60 MB client",
    ),
    "surya-up": (
        "Surya 2.5, small images scaled up",
        "OpenRAIL-M modified ($2M cap)",
        "836 MB weights + 60 MB client",
    ),
}
CUDA_BUILD_MB: Final = 1400
PICTURES: Final = ("photo", "image", "synthetic-photo", "digital-image")
COUNT_KEYS: Final = (
    "truth",
    "recovered",
    "exact",
    "with_description",
    "description_attached",
    "junk_shown",
    "keton_same",
)
HEADER: Final = [
    "reader",
    "owner photos (23 Hebrew): rec / exact / desc / junk shown / Keton",
    "phone photos (6): rec / Keton",
    "digital images (17): rec / Keton",
    "#505 units (14): rec / exact / desc / junk shown / Keton",
    "#505 pictures (6): rec / Keton",
    "#505 PDF pages rendered (8): rec / Keton",
    "s/page measured (photos / #505; GPU for models, CPU for Tesseract)",
    "s/page CPU only (est.)",
    "loops (pages hitting the token limit)",
    "VRAM peak (whole card)",
    "licence",
    "install",
]


def read_json(path: Path) -> Any:
    """The JSON document in ``path``."""
    return json.loads(path.read_text(encoding="utf-8"))


def pct(group: dict[str, Any], num: str, den: str = "truth") -> str:
    """``num`` as a whole percent of ``den`` in a score group, or ``-``."""
    if not group or not group.get(den):
        return "-"
    return f"{100 * group[num] / group[den]:.0f}%"


def secs(value: float | None) -> str:
    """A seconds figure with one decimal under ten."""
    if value is None:
        return "-"
    return f"{value:.1f}" if value < 10 else f"{value:.0f}"


class Run:
    """One bake-off run folder, read lazily."""

    def __init__(self, root: Path) -> None:
        self.root = root
        self.out = root / "out"
        models = root / "harness" / "models.json"
        self.models: dict[str, dict[str, Any]] = (
            read_json(models) if models.is_file() else {}
        )
        cpu = self.out / "cpu.json"
        self.cpu: dict[str, Any] = read_json(cpu) if cpu.is_file() else {}
        self.cpu.update(FIXED_CPU)

    def weights_mb(self, key: str) -> int:
        """Size of a model's weights and projector on disk, in MB."""
        cfg = self.models[key]
        folder = self.root / "models" / cfg["dir"]
        files: list[Path] = [folder / cfg["model"], folder / cfg["mmproj"]]
        size: int = sum(f.stat().st_size for f in files if f.is_file())
        return round(size / 1e6)

    def vram(self, folder: Path) -> str:
        """Peak VRAM over a reader's GPU runs, or ``-``."""
        runs = folder / "_run.json"
        if not runs.is_file():
            return "-"
        peaks = [r.get("peak_vram_mib") for r in read_json(runs) if not r.get("cpu")]
        found = [p for p in peaks if p]
        return f"{max(found) / 1024:.1f} GB" if found else "-"

    def loops(self, reader: str) -> str:
        """Pages that ran to the output-token limit, of all pages read."""
        reader = reader.removesuffix("+guard")
        if not reader.startswith("vlm-"):
            return "-"
        pages_read = hit = 0
        for source in ("photos", "505"):
            for path in (self.out / source / reader).glob("*.json"):
                if path.name.startswith("_") or path.name.endswith(".html.json"):
                    continue
                pages = read_json(path).get("pages")
                if not isinstance(pages, list):
                    continue
                for page in pages:
                    pages_read += 1
                    hit += page.get("finish_reason") == "length"
        return f"{hit}/{pages_read}" if pages_read else "-"

    def describe(self, reader: str) -> tuple[str, str, str]:
        """Licence, install size and VRAM of a reader."""
        if reader in KNOWN:
            _, licence, size = KNOWN[reader]
            vram = "none (CPU)"
            log = self.root / "logs" / "surya_vram.txt"
            if reader.startswith("surya") and log.exists():
                samples = [int(x) for x in log.read_text().split() if x.isdigit()]
                if samples:
                    vram = f"{max(samples) / 1024:.1f} GB"
            return licence, size, vram
        base = reader.removesuffix("+guard")
        key = (
            base.removeprefix("vlm-")
            .removesuffix("-cpu")
            .removesuffix("-rp1.1")
            .removesuffix("-native")
        )
        cfg = self.models.get(key, {})
        size = "-"
        if cfg:
            size = (
                f"{self.weights_mb(key) / 1000:.1f} GB weights + llama.cpp CUDA "
                f"{CUDA_BUILD_MB / 1000:.1f} GB"
            )
        vram = self.vram(self.out / "photos" / base)
        return cfg.get("licence", "-"), size, vram


def aggregate(report: Report, reader: str, kinds: tuple[str, ...]) -> dict[str, Any]:
    """Counts summed over the menus of the given kinds."""
    total = dict.fromkeys(COUNT_KEYS, 0)
    menus = report["readers"].get(reader, {}).get("menus", {})
    for menu, counts in menus.items():
        if report["menus"][menu]["kind"] in kinds:
            for key in COUNT_KEYS:
                total[key] += counts[key]
    return total if total["truth"] else {}


def row(run: Run, reader: str, photos: Report, old: Report) -> list[str]:
    """One table row for a reader."""
    p = photos["readers"].get(reader, {})
    o = old["readers"].get(reader, {})
    pa = p.get("groups", {}).get("all", {})
    pp = p.get("groups", {}).get("hebrew phone photos", {})
    pd = p.get("groups", {}).get("hebrew digital images", {})
    oa = o.get("groups", {}).get("all", {})
    opic = aggregate(old, reader, PICTURES)
    opdf = aggregate(old, reader, ("pdf-page",))
    licence, size, vram = run.describe(reader)
    cpu = run.cpu.get(reader.removesuffix("+guard"))
    if isinstance(cpu, dict):
        cpu = cpu["estimate_seconds"]
    if cpu is None:
        cpu_text = "-"
    elif isinstance(cpu, str):
        cpu_text = cpu
    else:
        cpu_text = f"about {secs(cpu)}"
    desc = "description_attached"
    return [
        reader,
        f"{pct(pa, 'recovered')} / {pct(pa, 'exact')} / "
        f"{pct(pa, desc, 'with_description')} / {pa.get('junk_shown', '-')} / "
        f"{pct(pa, 'keton_same')}",
        f"{pct(pp, 'recovered')} / {pct(pp, 'keton_same')}",
        f"{pct(pd, 'recovered')} / {pct(pd, 'keton_same')}",
        f"{pct(oa, 'recovered')} / {pct(oa, 'exact')} / "
        f"{pct(oa, desc, 'with_description')} / {oa.get('junk_shown', '-')} / "
        f"{pct(oa, 'keton_same')}",
        f"{pct(opic, 'recovered')} / {pct(opic, 'keton_same')}",
        f"{pct(opdf, 'recovered')} / {pct(opdf, 'keton_same')}",
        f"{secs(p.get('seconds_per_page'))} / {secs(o.get('seconds_per_page'))}",
        cpu_text,
        run.loops(reader),
        vram,
        licence,
        size,
    ]


def table(run: Run, readers: list[str], photos: Report, old: Report) -> str:
    """A Markdown table of the readers."""
    lines = ["| " + " | ".join(HEADER) + " |", "|" + "---|" * len(HEADER)]
    lines.extend("| " + " | ".join(row(run, r, photos, old)) + " |" for r in readers)
    return "\n".join(lines)


def keton_share(photos: Report, reader: str) -> float:
    """Sort key: the reader's Keton agreement on the photos, best first."""
    group = photos["readers"].get(reader, {}).get("groups", {}).get("all", {})
    return -(group["keton_same"] / group["truth"]) if group.get("truth") else 0.0


def main(argv: list[str] | None = None) -> int:
    """Print the four tables to stdout."""
    parser = argparse.ArgumentParser(description="Bake-off tables from score reports")
    parser.add_argument(
        "--root", type=Path, required=True, help="the bake-off run folder"
    )
    args = parser.parse_args(argv)
    run = Run(args.root)
    photos: Report = read_json(run.out / "scores_photos.json")
    old: Report = read_json(run.out / "scores_505.json")
    readers = sorted(set(photos["readers"]) | set(old["readers"]))
    bounds = [r for r in readers if r.startswith("truth-")]
    classic = [r for r in readers if r == "served" or r.startswith("tess-")]
    vlm = [r for r in readers if r not in bounds and r not in classic]

    def key(reader: str) -> float:
        return keton_share(photos, reader)

    print("## Bounds (the hand transcription itself)\n")
    print(table(run, bounds, photos, old))
    print("\n## Family 1: classic OCR\n")
    print(table(run, sorted(classic, key=key), photos, old))
    print("\n## Family 2: vision-language models (and Surya)\n")
    print(table(run, sorted(vlm, key=key), photos, old))
    print("\n## Combined, by Keton agreement on the owner's photos\n")
    print(table(run, sorted(classic + vlm, key=key), photos, old))
    return 0


if __name__ == "__main__":
    sys.exit(main())
