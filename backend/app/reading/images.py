"""A photographed page as a one-page PDF, so PDFium decodes and scales it.

Tesseract reads small text badly: #505 measured +30 points of recovered
Hebrew dishes once a small picture was scaled up (its short side towards
2400 px, at most 3x). The backend has no imaging library, but it has PDFium
(pypdfium2), which decodes JPEG and Flate images. :func:`image_pdf`
therefore wraps the photograph's own bytes in a one-page PDF, unchanged
where PDF can carry them, which the reader renders one pixel to a point and
scales up with :func:`lanczos_scale` (PDFium's own smoothed scaling reads
worse):

* **JPEG** as a ``DCTDecode`` image, turned upright by the EXIF orientation
  tag through the page's matrix;
* **PNG** without alpha (grey, RGB or palette, not interlaced) as a
  ``FlateDecode`` image with PNG predictors: the PNG's own compressed rows;
* **PNG with alpha** (8-bit, not interlaced) decoded here, laid on white and
  turned grey, then stored as a ``FlateDecode`` grey image.

Anything else (WebP, an interlaced or 16-bit-alpha PNG, an unknown format)
gives ``None``, and the caller hands the bytes to Tesseract as they are,
unscaled, unless :func:`too_large_to_hand_over` says what they would unpack
to is too much (#807).

Pure: no I/O; every function returns ``None`` rather than raise on bytes it
cannot read.
"""

import struct
import zlib
from dataclasses import dataclass
from typing import Final

import numpy as np

TARGET_SHORT_SIDE: Final = 2400
"""The short side, in pixels, a small picture is scaled up towards (#505)."""

MAX_UPSCALE: Final = 3.0
"""The most a picture is scaled up (#505)."""

MAX_RENDER_SIDE: Final = 7000
"""The longest side, in pixels, a rendered picture may have."""

MAX_DECODED_PIXELS: Final = 12_000_000
"""The most pixels a PNG with alpha is decoded here; a larger one goes to
Tesseract unscaled."""


MAX_RAW_PIXELS: Final = 40_000_000
"""The most pixels a picture handed to Tesseract as it is may have (#807):
Tesseract unpacks it itself, four bytes a pixel, with no bound of ours."""


@dataclass(frozen=True, slots=True)
class ImagePdf:
    """A picture wrapped as a one-page PDF: the page is ``width`` x ``height``
    points, one point per pixel of the upright picture, and ``scale`` is how
    much to render it by."""

    pdf: bytes
    width: int
    height: int
    scale: float


def upscale_factor(width: int, height: int) -> float:
    """How much a ``width`` x ``height`` picture is scaled up: until its short
    side reaches :data:`TARGET_SHORT_SIDE`, at most :data:`MAX_UPSCALE`,
    never down, and never past :data:`MAX_RENDER_SIDE` on the long side."""
    short, long = min(width, height), max(width, height)
    if short <= 0:
        return 1.0
    factor = min(MAX_UPSCALE, max(1.0, TARGET_SHORT_SIDE / short))
    if long * factor > MAX_RENDER_SIDE:
        factor = max(MAX_RENDER_SIDE / long, 0.1)
    return factor


def sniff(data: bytes) -> str | None:
    """The picture format ``data`` starts with: ``jpeg``, ``png``, ``webp``
    or ``pdf``; ``None`` for anything else."""
    if data.startswith(b"\xff\xd8\xff"):
        return "jpeg"
    if data.startswith(b"\x89PNG\r\n\x1a\n"):
        return "png"
    if data[:4] == b"RIFF" and data[8:12] == b"WEBP":
        return "webp"
    if data.lstrip()[:5] == b"%PDF-":
        return "pdf"
    return None


def picture_size(data: bytes) -> tuple[int, int] | None:
    """The width and height a JPEG, PNG or WebP says it has; ``None`` for
    anything else and for a header that does not read."""
    match sniff(data):
        case "jpeg":
            info = jpeg_info(data)
            return None if info is None else (info.width, info.height)
        case "png":
            if len(data) < 24 or data[12:16] != b"IHDR":
                return None
            width, height = struct.unpack(">II", data[16:24])
            return width, height
        case "webp":
            return _webp_size(data)
        case _:
            return None


def _webp_size(data: bytes) -> tuple[int, int] | None:
    """The size in the first chunk of the WebP ``data``: the canvas of an
    extended one (``VP8X``), else the lossless or the lossy frame's own."""
    kind, body = data[12:16], data[20:30]
    if len(body) < 10:
        return None
    if kind == b"VP8X":
        return (
            int.from_bytes(body[4:7], "little") + 1,
            int.from_bytes(body[7:10], "little") + 1,
        )
    if kind == b"VP8L" and body[0] == 0x2F:
        bits = int.from_bytes(body[1:5], "little")
        return (bits & 0x3FFF) + 1, (bits >> 14 & 0x3FFF) + 1
    if kind == b"VP8 " and body[3:6] == b"\x9d\x01\x2a":
        width, height = struct.unpack("<HH", body[6:10])
        return width & 0x3FFF, height & 0x3FFF
    return None


def too_large_to_hand_over(data: bytes) -> bool:
    """Whether the picture ``data`` may not go to Tesseract as it is: it says
    it has more than :data:`MAX_RAW_PIXELS`, or it does not say how large it
    is, which no picture Tesseract could read does (#807)."""
    size = picture_size(data)
    return size is None or size[0] * size[1] > MAX_RAW_PIXELS


def image_pdf(data: bytes) -> ImagePdf | None:
    """``data`` (a JPEG or a PNG) as a one-page PDF to render; ``None`` when
    it is neither or cannot be carried (see the module docstring)."""
    kind = sniff(data)
    if kind == "jpeg":
        return _jpeg_pdf(data)
    if kind == "png":
        return _png_pdf(data)
    return None


# --- scaling up ----------------------------------------------------------------


def lanczos_scale(pixels: np.ndarray, factor: float) -> np.ndarray:
    """``pixels`` (8-bit grey, ``height`` x ``width``) scaled by ``factor``
    with a Lanczos-3 filter, rows then columns: the sharp scaling #505
    measured Tesseract on (PDFium's own image smoothing reads worse). A
    factor of 1 or less, or an empty image, comes back as it is."""
    if factor <= 1.0 or pixels.size == 0:
        return pixels
    height, width = pixels.shape
    out_height = max(1, round(height * factor))
    out_width = max(1, round(width * factor))
    image = pixels.astype(np.float32)
    rows_index, rows_weight = _lanczos_taps(height, out_height)
    tall = np.zeros((out_height, width), dtype=np.float32)
    for tap in range(rows_index.shape[1]):
        tall += rows_weight[:, tap, None] * image[rows_index[:, tap], :]
    cols_index, cols_weight = _lanczos_taps(width, out_width)
    wide = np.zeros((out_height, out_width), dtype=np.float32)
    for tap in range(cols_index.shape[1]):
        wide += cols_weight[None, :, tap] * tall[:, cols_index[:, tap]]
    return np.clip(np.rint(wide), 0, 255).astype(np.uint8)


_LANCZOS_A: Final = 3


def _lanczos_taps(size: int, out_size: int) -> tuple[np.ndarray, np.ndarray]:
    """For each of ``out_size`` samples scaled up from ``size``, the
    indices of the six input samples under the filter (clamped to the
    edges) and their normalised weights."""
    scale = size / out_size
    centres = (np.arange(out_size, dtype=np.float64) + 0.5) * scale - 0.5
    first = np.floor(centres).astype(np.int64) - (_LANCZOS_A - 1)
    offsets = np.arange(2 * _LANCZOS_A, dtype=np.int64)
    taps = first[:, None] + offsets[None, :]
    distance = centres[:, None] - taps
    weights = np.sinc(distance) * np.sinc(distance / _LANCZOS_A)
    weights[np.abs(distance) >= _LANCZOS_A] = 0.0
    weights /= weights.sum(axis=1, keepdims=True)
    return np.clip(taps, 0, size - 1), weights.astype(np.float32)


# --- JPEG --------------------------------------------------------------------------

_SOF_MARKERS: Final = frozenset(
    {0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7, 0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF}
)


@dataclass(frozen=True, slots=True)
class JpegInfo:
    """What a JPEG's header says: its size, colour components, EXIF
    orientation (1 to 8) and whether an Adobe marker inverts CMYK."""

    width: int
    height: int
    components: int
    orientation: int
    adobe: bool


def jpeg_info(data: bytes) -> JpegInfo | None:
    """The header of the JPEG ``data``, or ``None`` when it has no frame."""
    index = 2
    orientation = 1
    adobe = False
    while index + 4 <= len(data):
        if data[index] != 0xFF:
            return None
        marker = data[index + 1]
        if marker == 0xFF:
            index += 1
            continue
        if marker in (0xD8, 0x01) or 0xD0 <= marker <= 0xD7:
            index += 2
            continue
        length = struct.unpack(">H", data[index + 2 : index + 4])[0]
        segment = data[index + 4 : index + 2 + length]
        if marker == 0xE1 and segment.startswith(b"Exif\x00\x00"):
            orientation = _exif_orientation(segment[6:]) or 1
        elif marker == 0xEE and segment.startswith(b"Adobe"):
            adobe = True
        elif marker in _SOF_MARKERS and len(segment) >= 6:
            height, width = struct.unpack(">HH", segment[1:5])
            components = segment[5]
            if width == 0 or height == 0:
                return None
            return JpegInfo(width, height, components, orientation, adobe)
        elif marker == 0xDA:
            return None
        index += 2 + length
    return None


def _exif_orientation(tiff: bytes) -> int | None:
    """The orientation tag (0x0112) of a TIFF-structured EXIF block."""
    if len(tiff) < 8:
        return None
    order = {b"II": "<", b"MM": ">"}.get(tiff[:2])
    if order is None:
        return None
    (offset,) = struct.unpack(order + "I", tiff[4:8])
    if offset + 2 > len(tiff):
        return None
    (count,) = struct.unpack(order + "H", tiff[offset : offset + 2])
    for entry in range(count):
        start = offset + 2 + entry * 12
        if start + 12 > len(tiff):
            return None
        tag, kind = struct.unpack(order + "HH", tiff[start : start + 4])
        if tag == 0x0112 and kind == 3:
            (value,) = struct.unpack(order + "H", tiff[start + 8 : start + 10])
            return value if 1 <= value <= 8 else None
    return None


def orientation_matrix(
    orientation: int, width: int, height: int
) -> tuple[tuple[float, ...], int, int]:
    """The PDF ``cm`` matrix that draws a ``width`` x ``height`` picture
    upright for its EXIF ``orientation``, and the upright page's size."""
    w, h = float(width), float(height)
    matrices: dict[int, tuple[float, ...]] = {
        1: (w, 0, 0, h, 0, 0),
        2: (-w, 0, 0, h, w, 0),
        3: (-w, 0, 0, -h, w, h),
        4: (w, 0, 0, -h, 0, h),
        5: (0, -w, -h, 0, h, w),
        6: (0, -w, h, 0, 0, w),
        7: (0, w, h, 0, 0, 0),
        8: (0, w, -h, 0, h, 0),
    }
    matrix = matrices.get(orientation, matrices[1])
    if orientation in (5, 6, 7, 8):
        return matrix, height, width
    return matrix, width, height


def _jpeg_pdf(data: bytes) -> ImagePdf | None:
    info = jpeg_info(data)
    if info is None or info.components not in (1, 3, 4):
        return None
    colour_space = {1: "/DeviceGray", 3: "/DeviceRGB", 4: "/DeviceCMYK"}[
        info.components
    ]
    decode = " /Decode [1 0 1 0 1 0 1 0]" if info.components == 4 and info.adobe else ""
    image = (
        f"/Type /XObject /Subtype /Image /Width {info.width} /Height {info.height} "
        f"/ColorSpace {colour_space} /BitsPerComponent 8 /Filter /DCTDecode{decode}"
    )
    matrix, page_width, page_height = orientation_matrix(
        info.orientation, info.width, info.height
    )
    return ImagePdf(
        pdf=_one_page_pdf(image, data, matrix, page_width, page_height),
        width=page_width,
        height=page_height,
        scale=upscale_factor(page_width, page_height),
    )


# --- PNG ---------------------------------------------------------------------------


@dataclass(frozen=True, slots=True)
class PngInfo:
    """A PNG's header and its compressed rows."""

    width: int
    height: int
    bit_depth: int
    colour_type: int
    interlaced: bool
    palette: bytes
    idat: bytes


def png_info(data: bytes) -> PngInfo | None:
    """The chunks of the PNG ``data`` that matter here, or ``None`` when it
    is not a well-formed PNG."""
    index = 8
    header: tuple[int, int, int, int, int] | None = None
    palette = b""
    idat: list[bytes] = []
    while index + 8 <= len(data):
        length, kind = struct.unpack(">I4s", data[index : index + 8])
        body = data[index + 8 : index + 8 + length]
        if len(body) != length:
            return None
        if kind == b"IHDR" and length >= 13:
            width, height, depth, colour, _, _, interlace = struct.unpack(
                ">IIBBBBB", body[:13]
            )
            header = (width, height, depth, colour, interlace)
        elif kind == b"PLTE":
            palette = body
        elif kind == b"IDAT":
            idat.append(body)
        elif kind == b"IEND":
            break
        index += 12 + length
    if header is None or not idat or header[0] == 0 or header[1] == 0:
        return None
    width, height, depth, colour, interlace = header
    return PngInfo(
        width, height, depth, colour, interlace != 0, palette, b"".join(idat)
    )


_CHANNELS: Final = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}


def _png_pdf(data: bytes) -> ImagePdf | None:
    info = png_info(data)
    if info is None or info.interlaced or info.colour_type not in _CHANNELS:
        return None
    channels = _CHANNELS[info.colour_type]
    if info.colour_type in (0, 2, 3):
        if info.colour_type == 3:
            if not info.palette or len(info.palette) % 3:
                return None
            entries = len(info.palette) // 3
            colour_space = f"[/Indexed /DeviceRGB {entries - 1} <{info.palette.hex()}>]"
        else:
            colour_space = "/DeviceGray" if channels == 1 else "/DeviceRGB"
        image = (
            f"/Type /XObject /Subtype /Image /Width {info.width} /Height {info.height} "
            f"/ColorSpace {colour_space} /BitsPerComponent {info.bit_depth} "
            f"/Filter /FlateDecode /DecodeParms << /Predictor 15 /Colors {channels} "
            f"/BitsPerComponent {info.bit_depth} /Columns {info.width} >>"
        )
        stream = info.idat
    else:
        grey = _grey_over_white(info, channels)
        if grey is None:
            return None
        image = (
            f"/Type /XObject /Subtype /Image /Width {info.width} /Height {info.height} "
            "/ColorSpace /DeviceGray /BitsPerComponent 8 /Filter /FlateDecode"
        )
        stream = zlib.compress(grey, 6)
    matrix, width, height = orientation_matrix(1, info.width, info.height)
    return ImagePdf(
        pdf=_one_page_pdf(image, stream, matrix, width, height),
        width=width,
        height=height,
        scale=upscale_factor(width, height),
    )


def _grey_over_white(info: PngInfo, channels: int) -> bytes | None:
    """An 8-bit PNG with alpha decoded, laid on white and turned grey: one
    byte a pixel, rows top to bottom; ``None`` when it cannot be."""
    if info.bit_depth != 8 or info.width * info.height > MAX_DECODED_PIXELS:
        return None
    try:
        raw = zlib.decompress(info.idat)
    except zlib.error:
        return None
    rows = unfilter(raw, info.width, info.height, channels)
    if rows is None:
        return None
    pixels = (
        np.frombuffer(rows, dtype=np.uint8)
        .reshape(info.height, info.width, channels)
        .astype(np.float32)
    )
    alpha = pixels[..., -1] / 255.0
    if channels == 4:
        luma = 0.299 * pixels[..., 0] + 0.587 * pixels[..., 1] + 0.114 * pixels[..., 2]
    else:
        luma = pixels[..., 0]
    grey = luma * alpha + 255.0 * (1.0 - alpha)
    result: bytes = np.clip(np.rint(grey), 0, 255).astype(np.uint8).tobytes()
    return result


def unfilter(raw: bytes, width: int, height: int, channels: int) -> bytes | None:
    """PNG's row filters undone for an 8-bit image of ``channels`` channels:
    the pixel bytes, rows top to bottom, or ``None`` when ``raw`` is short or
    names an unknown filter."""
    stride = width * channels
    if len(raw) < height * (stride + 1):
        return None
    out = bytearray(height * stride)
    previous = bytearray(stride)
    for row in range(height):
        start = row * (stride + 1)
        kind = raw[start]
        line = bytearray(raw[start + 1 : start + 1 + stride])
        if kind == 1:
            data = np.frombuffer(bytes(line), dtype=np.uint8).reshape(width, channels)
            line = bytearray(
                (np.cumsum(data, axis=0, dtype=np.uint32) % 256)
                .astype(np.uint8)
                .tobytes()
            )
        elif kind == 2:
            line = bytearray(
                (
                    (
                        np.frombuffer(bytes(line), np.uint8).astype(np.uint16)
                        + np.frombuffer(bytes(previous), np.uint8)
                    )
                    % 256
                )
                .astype(np.uint8)
                .tobytes()
            )
        elif kind == 3:
            for index in range(stride):
                left = line[index - channels] if index >= channels else 0
                line[index] = (line[index] + ((left + previous[index]) >> 1)) & 0xFF
        elif kind == 4:
            for index in range(stride):
                if index >= channels:
                    left = line[index - channels]
                    upper_left = previous[index - channels]
                else:
                    left = upper_left = 0
                up = previous[index]
                estimate = left + up - upper_left
                distance_left = abs(estimate - left)
                distance_up = abs(estimate - up)
                distance_upper_left = abs(estimate - upper_left)
                if (
                    distance_left <= distance_up
                    and distance_left <= distance_upper_left
                ):
                    predictor = left
                elif distance_up <= distance_upper_left:
                    predictor = up
                else:
                    predictor = upper_left
                line[index] = (line[index] + predictor) & 0xFF
        elif kind != 0:
            return None
        out[row * stride : (row + 1) * stride] = line
        previous = line
    return bytes(out)


# --- the PDF -----------------------------------------------------------------------


def _number(value: float) -> str:
    return str(int(value)) if float(value).is_integer() else f"{value:.4f}"


def _one_page_pdf(
    image: str,
    stream: bytes,
    matrix: tuple[float, ...],
    width: int,
    height: int,
) -> bytes:
    """A one-page PDF of ``width`` x ``height`` points whose only content
    draws the image XObject (``image`` its dictionary, ``stream`` its data)
    with ``matrix``."""
    content = (
        "q " + " ".join(_number(value) for value in matrix) + " cm /Im0 Do Q"
    ).encode("ascii")
    objects = [
        b"<< /Type /Catalog /Pages 2 0 R >>",
        b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
        (
            f"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 {width} {height}] "
            "/Resources << /XObject << /Im0 4 0 R >> >> /Contents 5 0 R >>"
        ).encode("ascii"),
        f"<< {image} /Length {len(stream)} >>\nstream\n".encode("ascii")
        + stream
        + b"\nendstream",
        f"<< /Length {len(content)} >>\nstream\n".encode("ascii")
        + content
        + b"\nendstream",
    ]
    out = bytearray(b"%PDF-1.5\n%\xe2\xe3\xcf\xd3\n")
    offsets: list[int] = []
    for number, body in enumerate(objects, start=1):
        offsets.append(len(out))
        out += f"{number} 0 obj\n".encode("ascii") + body + b"\nendobj\n"
    xref = len(out)
    out += f"xref\n0 {len(objects) + 1}\n0000000000 65535 f \n".encode("ascii")
    for offset in offsets:
        out += f"{offset:010d} 00000 n \n".encode("ascii")
    trailer = f"<< /Size {len(objects) + 1} /Root 1 0 R >>"
    out += f"trailer\n{trailer}\nstartxref\n{xref}\n%%EOF\n".encode("ascii")
    return bytes(out)
