"""The process that opens a request's PDFs and pictures (#760).

``python -m app.reading.pdf_worker <command> ...``, started by
:mod:`app.reading.pdf_process` with the file on its standard input. A file
somebody sent decides how much work and memory PDFium takes: 2.4 KB of PDF
that draws one form forty times took 3.9 GiB before its characters could
even be counted, inside one call nothing can interrupt. So the files are
opened here and not in the server: this process gives itself
:data:`MEMORY_LIMIT_BYTES` at most, and the server ends it when the read's
time is up. Its environment holds none of the server's settings.

Commands, each writing one or more JSON lines:

* ``text <pages> <chars a page> <chars in all>``: the text layer of a PDF's
  first ``pages`` pages. First ``{"count": <pages in the PDF>}``, or
  ``{"damaged": true}``; then one line per page, written as soon as it is
  read, so what was read before the process was ended is not lost:
  ``{"width", "height", "chars", "words"}`` with ``words`` ``null`` when
  the text layer is not worth reading, ``{"failed": true}`` for a page
  PDFium cannot parse or one over the characters a page may hold, and
  ``{"full": true}``, the last line, when the page would pass the
  characters allowed in all.
* ``page <index> <scale>``: that page drawn in grey.
* ``photo``: a JPEG or PNG decoded in grey and scaled up.
* ``upright <scale> <turn>``: a JPEG or PNG turned the way it is to be seen, and
  ``turn`` quarters more against the clock, in grey, at ``scale`` (at most 1),
  as a PNG after an empty JSON object (D107).

``page`` and ``photo`` write ``{"width", "height", "scale"}`` and then the picture's
PGM bytes; all three write ``{"none": true}`` when it cannot be drawn.
"""

import json
import sys
from collections.abc import Sequence
from typing import Any, BinaryIO, Final

import numpy as np

from app.reading import images, pdf, sendable
from app.reading.words import Word

MEMORY_LIMIT_BYTES: Final = 768 * 1024 * 1024
"""The most address space the process may take, where the system can bound
it (not on Windows). Everything over it fails, and ends this process only."""


def limit_memory(limit: int = MEMORY_LIMIT_BYTES) -> None:
    """Bound this process's address space to ``limit`` bytes; nothing where
    the system has no such limit."""
    try:
        import resource
    except ImportError:  # Windows.
        return
    _soft, hard = resource.getrlimit(resource.RLIMIT_AS)
    if hard != resource.RLIM_INFINITY:
        limit = min(limit, hard)
    resource.setrlimit(resource.RLIMIT_AS, (limit, limit))


def _line(output: BinaryIO, value: dict[str, Any]) -> None:
    output.write(json.dumps(value, separators=(",", ":")).encode("ascii") + b"\n")
    output.flush()


def word_row(word: Word) -> list[Any]:
    """``word`` as its JSON row, read back by
    ``app.reading.pdf_process``."""
    return [word.text, word.x0, word.y0, word.x1, word.y1, word.size, word.bold]


def write_text(
    data: bytes,
    output: BinaryIO,
    *,
    max_pages: int,
    max_page_chars: int,
    max_chars: int,
) -> None:
    """The ``text`` command."""
    with pdf.open_pdf(data) as document:
        if document is None:
            _line(output, {"damaged": True})
            return
        count = pdf.page_count(document)
        _line(output, {"count": count})
        left = max_chars
        for index in range(min(count, max_pages)):
            try:
                page = pdf.text_page(document, index, min(max_page_chars, left))
            except pdf.TooManyCharacters as error:
                if error.chars > max_page_chars:
                    _line(output, {"failed": True})
                    continue
                _line(output, {"full": True})
                return
            except Exception:  # A page PDFium cannot parse adds nothing.
                _line(output, {"failed": True})
                continue
            left -= page.chars
            words = [word_row(word) for word in page.words] if page.usable else None
            _line(
                output,
                {
                    "width": page.width,
                    "height": page.height,
                    "chars": page.chars,
                    "words": words,
                },
            )


def write_page(data: bytes, output: BinaryIO, *, index: int, scale: float) -> None:
    """The ``page`` command."""
    with pdf.open_pdf(data) as document:
        grey = None if document is None else pdf.render_grey(document, index, scale)
    _picture(output, grey, 1.0)


def write_photo(data: bytes, output: BinaryIO) -> None:
    """The ``photo`` command: a photograph decoded in grey through PDFium,
    one pixel to a point, then scaled up (Lanczos) when it is small."""
    wrapped = images.image_pdf(data)
    pixels = None
    if wrapped is not None:
        with pdf.open_pdf(wrapped.pdf) as document:
            if document is not None:
                pixels = pdf.render_pixels(document, 0, 1.0, exact=True)
    if wrapped is None or pixels is None:
        _picture(output, None, 1.0)
        return
    grey = pdf.grey_image(images.lanczos_scale(pixels, wrapped.scale))
    scale = grey.width / pixels.shape[1] if pixels.shape[1] else 1.0
    _picture(output, grey, scale)


def write_upright(data: bytes, output: BinaryIO, *, scale: float, turn: int) -> None:
    """The ``upright`` command."""
    wrapped = images.image_pdf(data)
    pixels = None
    if wrapped is not None:
        with pdf.open_pdf(wrapped.pdf) as document:
            if document is not None:
                pixels = pdf.render_pixels(document, 0, scale, exact=scale == 1)
    if pixels is None:
        _line(output, {"none": True})
        return
    png = sendable.grey_png(np.rot90(pixels, turn))
    _line(output, {})
    output.write(png)
    output.flush()


def _picture(output: BinaryIO, grey: pdf.GreyImage | None, scale: float) -> None:
    if grey is None:
        _line(output, {"none": True})
        return
    _line(output, {"width": grey.width, "height": grey.height, "scale": scale})
    output.write(grey.pgm)
    output.flush()


def main(arguments: Sequence[str], data: bytes, output: BinaryIO) -> None:
    """Run the command ``arguments`` name on ``data``."""
    match list(arguments):
        case ["text", pages, page_chars, chars]:
            write_text(
                data,
                output,
                max_pages=int(pages),
                max_page_chars=int(page_chars),
                max_chars=int(chars),
            )
        case ["page", index, scale]:
            write_page(data, output, index=int(index), scale=float(scale))
        case ["photo"]:
            write_photo(data, output)
        case ["upright", scale, turn]:
            write_upright(data, output, scale=float(scale), turn=int(turn))
        case _:
            raise SystemExit(2)


if __name__ == "__main__":  # pragma: no cover - runs in its own process
    limit_memory()
    main(sys.argv[1:], sys.stdin.buffer.read(), sys.stdout.buffer)
