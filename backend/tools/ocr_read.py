"""Read menu pages with free OCR engines, for the OCR evaluation (#505).

A person-run tool: it turns each menu of a manifest into text, once per
reader, and writes ``<out>/<reader>/<menu id>.txt`` plus one
``<out>/<reader>/_timing.json`` (seconds per page). ``tools/ocr_eval.py``
then parses that text and scores it. Nothing here is imported by the server,
no test runs an engine, and nothing leaves the machine.

The engines are not backend dependencies. Run it with an interpreter that
has ``pypdf``, ``pdfplumber``, ``pypdfium2`` and ``Pillow`` (a scratch venv,
not the backend's), and point it at a Tesseract 5 binary and the traineddata
folders::

    python backend/tools/ocr_read.py --units units.json --out out/text \\
        --tesseract tools/tesseract/tesseract.exe \\
        --tessdata fast=tools/tessdata_fast --tessdata best=tools/tessdata_best

``units.json`` is a list of ``{"id", "path", "pages"?, "lang"}``: a PDF
(``pages`` picks 1-based pages, all by default) or one image. ``lang`` is
``he`` or ``en``; the English-only readers run only on ``en`` menus.

The readers (``--readers`` takes a comma list of names or prefixes):

* ``layer-pypdf``, ``layer-pdfplumber``, ``layer-pdfium``: a PDF's own text
  layer, no OCR; they skip images.
* ``tess-<model>-<langs>-psm<N>-<prep>``: Tesseract through its command
  line, ``model`` one of the ``--tessdata`` names, ``langs`` ``heb+eng`` or
  ``eng``, ``psm`` the page segmentation mode, and ``prep`` the image
  preparation: ``raw`` (as rendered or photographed), ``up`` (greyscale,
  scaled up so the short side reaches 2400 px, at most 3x) or ``bin`` (``up``
  then a global Otsu threshold). A PDF page is rendered at ``--dpi``.
  ``tess-...-rows`` reads Tesseract's word boxes (TSV) instead of its text
  and moves each line that is only a price onto the text line level with it
  (:func:`rows_text`): Tesseract reads a column of prices as a block of its
  own, away from the dishes they belong to.
* ``surya``: Surya 2.5 (``surya-ocr``, a 689M-parameter OCR model served by
  ``llama-server``), full-page mode, its blocks' HTML turned into lines in
  Surya's reading order. Run with an interpreter that has ``surya-ocr`` and
  configure it with Surya's own environment variables: on Linux it starts
  ``llama-server`` itself (``LLAMA_CPP_BINARY``,
  ``SURYA_GGUF_LOCAL_MODEL_PATH``, ``SURYA_GGUF_LOCAL_MMPROJ_PATH``,
  ``LLAMA_CPP_NGL=0`` for CPU only); on Windows its starter fails
  (``os.WNOHANG``), so start ``llama-server -m <model> --mmproj <mmproj>
  --jinja --special --ctx-size 16384`` by hand and set
  ``SURYA_INFERENCE_URL=http://127.0.0.1:<port>/v1``.
  ``surya-up`` first scales a small image up in colour as ``up`` does.
  ``--readers surya`` or ``surya-up`` must be named: neither is in the
  default set.
"""

import argparse
import functools
import html as htmllib
import importlib
import json
import os
import re
import subprocess
import sys
import tempfile
import time
from collections.abc import Callable, Sequence
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Final

LAYER_READERS: Final = ("layer-pypdf", "layer-pdfplumber", "layer-pdfium")
"""The text-layer readers: PDFs only."""

SURYA: Final = "surya"
SURYA_UP: Final = "surya-up"
SURYA_READERS: Final = (SURYA, SURYA_UP)
"""The Surya readers' names; run only when ``--readers`` names them."""

ROWS: Final = "rows"
PSMS: Final = (3, 4, 6, 11)
PREPS: Final = ("raw", "up", "bin")
TARGET_SHORT_SIDE: Final = 2400
"""``up``: the short side, in pixels, a small image is scaled up to."""
MAX_UPSCALE: Final = 3.0


@dataclass(frozen=True)
class Unit:
    """One menu of the manifest."""

    id: str
    path: Path
    pages: tuple[int, ...] | None
    lang: str

    @property
    def is_pdf(self) -> bool:
        """Whether the menu is a PDF (else one image)."""
        return self.path.suffix.lower() == ".pdf"


@dataclass(frozen=True)
class TessReader:
    """A Tesseract configuration parsed from its reader name."""

    model: str
    langs: str
    psm: int
    prep: str
    rows: bool = False


def parse_tess_name(name: str) -> TessReader | None:
    """``tess-best-heb+eng-psm6-up`` (or ``...-up-rows``) as a
    :class:`TessReader`, or ``None``."""
    parts = name.split("-")
    rows = len(parts) == 6 and parts[5] == ROWS
    if rows:
        parts = parts[:5]
    if len(parts) != 5 or parts[0] != "tess" or not parts[3].startswith("psm"):
        return None
    try:
        psm = int(parts[3][3:])
    except ValueError:
        return None
    if parts[4] not in PREPS:
        return None
    return TessReader(model=parts[1], langs=parts[2], psm=psm, prep=parts[4], rows=rows)


def tess_names(models: Sequence[str], *, rows: bool = False) -> list[str]:
    """Every Tesseract reader name for ``models`` (the ``-rows`` ones if
    ``rows``)."""
    suffix = f"-{ROWS}" if rows else ""
    return [
        f"tess-{model}-{langs}-psm{psm}-{prep}{suffix}"
        for model in models
        for langs in ("heb+eng", "eng")
        for psm in PSMS
        for prep in PREPS
    ]


def selected(names: Sequence[str], wanted: str | None) -> list[str]:
    """The ``names`` a ``--readers`` value picks (exact names or prefixes)."""
    if not wanted:
        return list(names)
    keys = [key.strip() for key in wanted.split(",") if key.strip()]
    return [name for name in names if any(name.startswith(key) for key in keys)]


def _module(name: str) -> Any:
    return importlib.import_module(name)


def _upright(path: Path) -> Any:
    image_module = _module("PIL.Image")
    ops = _module("PIL.ImageOps")
    return ops.exif_transpose(image_module.open(path)).convert("RGB")


def _render(path: Path, page: int, dpi: int) -> Any:
    pdfium = _module("pypdfium2")
    document = pdfium.PdfDocument(str(path))
    try:
        return document[page - 1].render(scale=dpi / 72).to_pil().convert("RGB")
    finally:
        document.close()


def upscale_factor(size: tuple[int, int]) -> float:
    """How much ``up`` scales an image of ``size``: until its short side
    reaches ``TARGET_SHORT_SIDE``, at most ``MAX_UPSCALE``, never down."""
    return min(MAX_UPSCALE, max(1.0, TARGET_SHORT_SIDE / min(size)))


def upscaled(image: Any) -> Any:
    """``image`` scaled up by :func:`upscale_factor` (Lanczos)."""
    scale = upscale_factor(image.size)
    if scale == 1.0:
        return image
    target = (round(image.size[0] * scale), round(image.size[1] * scale))
    return image.resize(target, _module("PIL.Image").LANCZOS)


def prepared(image: Any, prep: str) -> Any:
    """``image`` (a Pillow image) prepared as ``prep`` names."""
    if prep == "raw":
        return image
    grey = upscaled(image.convert("L"))
    if prep == "up":
        return grey
    threshold = otsu(grey.histogram())
    return grey.point(lambda value: 255 if value > threshold else 0)


def otsu(histogram: Sequence[int]) -> int:
    """The Otsu threshold of a 256-bin greyscale histogram."""
    total = sum(histogram)
    if total == 0:
        return 127
    weighted = sum(index * count for index, count in enumerate(histogram))
    background = 0
    background_sum = 0.0
    best, best_between = 127, -1.0
    for index, count in enumerate(histogram):
        background += count
        if background == 0:
            continue
        foreground = total - background
        if foreground == 0:
            break
        background_sum += index * count
        mean_b = background_sum / background
        mean_f = (weighted - background_sum) / foreground
        between = background * foreground * (mean_b - mean_f) ** 2
        if between > best_between:
            best, best_between = index, between
    return best


def _tesseract(
    binary: Path, tessdata: Path, image: Any, reader: TessReader, work: Path
) -> str:
    with tempfile.NamedTemporaryFile(suffix=".png", dir=work, delete=False) as file:
        target = Path(file.name)
    try:
        image.save(target)
        result = subprocess.run(
            [
                str(binary),
                str(target),
                "stdout",
                "--tessdata-dir",
                str(tessdata),
                "-l",
                reader.langs,
                "--psm",
                str(reader.psm),
                # Not preserve_interword_spaces=1: with Hebrew it drops the
                # space before each line's last word (measured, #505).
                # Not the "tsv" config: Tesseract looks for it under
                # --tessdata-dir and, not finding it, prints plain text.
                *(["-c", "tessedit_create_tsv=1"] if reader.rows else []),
            ],
            capture_output=True,
            check=False,
            env={**os.environ, "OMP_THREAD_LIMIT": "1"},
        )
    finally:
        target.unlink(missing_ok=True)
    if result.returncode != 0:
        raise RuntimeError(result.stderr.decode("utf-8", "replace")[:300])
    # Tesseract's stdout on Windows ends lines with CRLF; kept, the file
    # written on Windows would read back with every line doubled.
    text = unix_lines(result.stdout.decode("utf-8", "replace"))
    return rows_text(text) if reader.rows else text


_BIDI: Final = re.compile("[\u200e\u200f\u202a-\u202e\u2066-\u2069\u061c]")
_LONE_PRICE: Final = re.compile(
    r"^(?:₪\s*)?\d{1,4}(?:[.,]\d{1,2})?(?:\s*/\s*\d{1,4})?"
    r"\s*(?:₪|ש\"ח|nis|ils)?$",
    re.IGNORECASE,
)


@dataclass
class OcrLine:
    """One line of Tesseract's TSV: its words in order and its box."""

    words: list[str]
    left: int
    top: int
    right: int
    bottom: int

    @property
    def text(self) -> str:
        """The words joined by a space, bidi marks removed."""
        return _BIDI.sub("", " ".join(self.words)).strip()


def tsv_lines(tsv: str) -> list[OcrLine]:
    """The lines of a Tesseract TSV in its reading order, each from its
    non-empty words (level 5)."""
    lines: dict[tuple[str, ...], OcrLine] = {}
    for row in tsv.splitlines()[1:]:
        cells = row.split("\t")
        if len(cells) < 12 or cells[0] != "5" or not cells[11].strip():
            continue
        word = cells[11].strip()
        left, top, width, height = (int(cell) for cell in cells[6:10])
        key = tuple(cells[1:5])
        line = lines.get(key)
        if line is None:
            lines[key] = OcrLine([word], left, top, left + width, top + height)
            continue
        line.words.append(word)
        line.left = min(line.left, left)
        line.top = min(line.top, top)
        line.right = max(line.right, left + width)
        line.bottom = max(line.bottom, top + height)
    return list(lines.values())


def rows_text(tsv: str) -> str:
    """The text of a Tesseract TSV, one line per OCR line, with each line
    that is only a price appended to the nearest text line beside it: one
    that overlaps it vertically by at least half the shorter of the two and
    does not overlap it horizontally. A price with no such line stays."""
    lines = tsv_lines(tsv)
    prices = {i for i, line in enumerate(lines) if _LONE_PRICE.match(line.text)}
    moved: dict[int, list[str]] = {}
    gone: set[int] = set()
    for i in sorted(prices):
        price = lines[i]
        best: tuple[int, int] | None = None
        for j, line in enumerate(lines):
            if j in prices:
                continue
            overlap = min(price.bottom, line.bottom) - max(price.top, line.top)
            shorter = min(price.bottom - price.top, line.bottom - line.top)
            gap = max(line.left - price.right, price.left - line.right)
            if overlap * 2 < shorter or gap < 0:
                continue
            if best is None or gap < best[0]:
                best = (gap, j)
        if best is not None:
            moved.setdefault(best[1], []).append(price.text)
            gone.add(i)
    return "\n".join(
        " ".join([line.text, *moved.get(j, [])])
        for j, line in enumerate(lines)
        if j not in gone
    )


def unix_lines(text: str) -> str:
    """``text`` with CRLF and lone CR line ends made LF."""
    return text.replace("\r\n", "\n").replace("\r", "\n")


_BREAKS: Final = re.compile(
    r"<\s*(br|/p|/div|/h[1-6]|/li|/tr|/td|/th|/caption|hr)\b[^>]*>", re.IGNORECASE
)
_ANY_TAG: Final = re.compile(r"<[^>]+>")


def html_lines(html: str) -> list[str]:
    """The text lines of one Surya block's HTML: a line per block-level
    element, ``<br>`` or table cell, entities decoded, blank lines dropped.

    Surya writes a multi-column menu as a table whose cells are a dish and
    its price; each cell becomes its own line(s), so a price lands on a line
    of its own after its dish, as a PDF's text layer has it."""
    text = htmllib.unescape(_ANY_TAG.sub("", _BREAKS.sub("\n", html)))
    return [" ".join(line.split()) for line in text.split("\n") if line.strip()]


def surya_text(blocks: Sequence[str]) -> str:
    """One page's text from its Surya blocks' HTML, in reading order: the
    blocks' lines, a blank line between blocks."""
    parts = ["\n".join(lines) for lines in map(html_lines, blocks) if lines]
    return "\n\n".join(parts)


class _Surya:
    """Surya's recognition predictor, started once; ``pages`` keeps every
    page's block HTML in reading order, for ``<menu id>.html.json``."""

    def __init__(self) -> None:
        inference = _module("surya.inference")
        recognition = _module("surya.recognition")
        self._manager = inference.SuryaInferenceManager()
        self._predictor = recognition.RecognitionPredictor(self._manager)
        self.pages: list[list[str]] = []

    def read(self, image: Any) -> str:
        page = self._predictor([image], full_page=True)[0]
        ordered = sorted(page.blocks, key=lambda block: block.reading_order)
        blocks = [str(block.html) for block in ordered if not block.skipped]
        self.pages.append(blocks)
        return surya_text(blocks)


def _layer_text(reader: str, path: Path, page: int) -> str:
    if reader == "layer-pypdf":
        pdf = _module("pypdf").PdfReader(str(path))
        return str(pdf.pages[page - 1].extract_text() or "")
    if reader == "layer-pdfplumber":
        with _module("pdfplumber").open(str(path)) as pdf:
            return str(pdf.pages[page - 1].extract_text() or "")
    pdfium = _module("pypdfium2")
    document = pdfium.PdfDocument(str(path))
    try:
        text_page = document[page - 1].get_textpage()
        return str(text_page.get_text_range())
    finally:
        document.close()


def _read_tess(
    binary: Path,
    tessdata: Path,
    reader: TessReader,
    work: Path,
    image_of: Callable[[int], Any],
    page: int,
) -> str:
    image = prepared(image_of(page), reader.prep)
    return _tesseract(binary, tessdata, image, reader, work)


def _read_surya(
    surya: _Surya, up: bool, image_of: Callable[[int], Any], page: int
) -> str:
    image = image_of(page)
    return surya.read(upscaled(image) if up else image)


def _pages(unit: Unit) -> list[int]:
    if not unit.is_pdf:
        return [1]
    if unit.pages:
        return list(unit.pages)
    count = len(_module("pypdf").PdfReader(str(unit.path)).pages)
    return list(range(1, count + 1))


def read_units(path: Path) -> list[Unit]:
    """The manifest at ``path``; relative paths are read from its folder."""
    raw = json.loads(path.read_text(encoding="utf-8"))
    units: list[Unit] = []
    for entry in raw:
        source = Path(entry["path"])
        if not source.is_absolute():
            source = path.parent / source
        pages = entry.get("pages")
        units.append(
            Unit(
                id=str(entry["id"]),
                path=source,
                pages=tuple(int(p) for p in pages) if pages else None,
                lang=str(entry.get("lang", "he")),
            )
        )
    return units


def main(argv: Sequence[str] | None = None) -> int:
    """Run the readers; 0 on success, 2 on a usage error."""
    parser = argparse.ArgumentParser(description=(__doc__ or "").split("\n", 1)[0])
    parser.add_argument("--units", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--tesseract", type=Path)
    parser.add_argument(
        "--tessdata",
        action="append",
        default=[],
        help="name=folder; repeatable (e.g. fast=..., best=...)",
    )
    parser.add_argument("--readers", help="comma list of names or prefixes")
    parser.add_argument("--only", help="comma list of menu ids")
    parser.add_argument("--dpi", type=int, default=300)
    a = parser.parse_args(argv)

    tessdata: dict[str, Path] = {}
    for item in a.tessdata:
        name, _, folder = item.partition("=")
        tessdata[name] = Path(folder)
    models = list(tessdata)
    names = selected(
        list(LAYER_READERS) + tess_names(models) + tess_names(models, rows=True),
        a.readers,
    )
    wanted_names = (a.readers or "").split(",")
    names += [name for name in SURYA_READERS if name in wanted_names]
    if any(name.startswith("tess-") for name in names) and a.tesseract is None:
        print("--tesseract is required for the tess- readers", file=sys.stderr)
        return 2
    units = read_units(a.units)
    if a.only:
        wanted = set(a.only.split(","))
        units = [unit for unit in units if unit.id in wanted]

    images: dict[tuple[str, int], Any] = {}
    surya: _Surya | None = None

    def image_of(unit: Unit, page: int) -> Any:
        key = (unit.id, page)
        if key not in images:
            images[key] = (
                _render(unit.path, page, a.dpi) if unit.is_pdf else _upright(unit.path)
            )
        return images[key]

    with tempfile.TemporaryDirectory() as scratch:
        work = Path(scratch)
        for name in names:
            folder = a.out / name
            folder.mkdir(parents=True, exist_ok=True)
            timing_path = folder / "_timing.json"
            timing: dict[str, list[float]] = (
                json.loads(timing_path.read_text(encoding="utf-8"))
                if timing_path.is_file()
                else {}
            )
            tess = parse_tess_name(name)
            is_layer = name in LAYER_READERS
            for unit in units:
                if is_layer and not unit.is_pdf:
                    continue
                if tess is not None and tess.langs == "eng" and unit.lang != "en":
                    continue
                read: Callable[[int], str]
                if is_layer:
                    read = functools.partial(_layer_text, name, unit.path)
                elif tess is not None:
                    read = functools.partial(
                        _read_tess,
                        a.tesseract,
                        tessdata[tess.model],
                        tess,
                        work,
                        functools.partial(image_of, unit),
                    )
                else:
                    if surya is None:
                        surya = _Surya()
                    read = functools.partial(
                        _read_surya,
                        surya,
                        name == SURYA_UP,
                        functools.partial(image_of, unit),
                    )
                texts: list[str] = []
                seconds: list[float] = []
                if surya is not None:
                    surya.pages = []
                for page in _pages(unit):
                    if not is_layer:
                        image_of(unit, page)  # render outside the timing
                    started = time.perf_counter()
                    texts.append(read(page))
                    seconds.append(round(time.perf_counter() - started, 3))
                (folder / f"{unit.id}.txt").write_text(
                    "\n\n".join(unix_lines(text) for text in texts),
                    encoding="utf-8",
                    newline="\n",
                )
                if name in SURYA_READERS and surya is not None:
                    (folder / f"{unit.id}.html.json").write_text(
                        json.dumps(surya.pages, ensure_ascii=False, indent=1),
                        encoding="utf-8",
                    )
                timing[unit.id] = seconds
                print(f"{name} {unit.id} {sum(seconds):.2f}s", flush=True)
            timing_path.write_text(json.dumps(timing, indent=1), encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main())
