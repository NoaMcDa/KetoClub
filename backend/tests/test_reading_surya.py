"""Tests for the Surya reader (#564) over a fake Surya server (respx): the
scale-up, Surya's blocks to lines, the retry, Tesseract in a rejected
page's place, the timeout, the loop guard on every page, and the lines to
dishes. No real Surya, Tesseract or menu is used: every line is invented."""

import base64
import json
import struct
import zlib
from collections.abc import Iterator
from typing import Any

import httpx
import pytest
import respx

from app.reading import surya
from app.reading.surya import (
    FULL_PAGE_PROMPT,
    MAX_PIXELS,
    MAX_TOKENS,
    MODEL,
    Completion,
    Rejected,
    SuryaReader,
    TimedOut,
    blocks_of,
    fit_size,
    html_lines,
    prepare,
    request_payload,
    strip_end_marker,
    surya_menu,
    surya_text,
    target_size,
)
from app.reading.surya_blocks import SuryaBlock, SuryaPage
from app.reading.tesseract import Tesseract
from app.services.surya_server import HttpSuryaServer
from tests.reading_support import FakeTesseract, ocr_line, ocr_line_rtl, png, tsv

SERVER = "http://surya.test:8094"
COMPLETIONS = f"{SERVER}/v1/chat/completions"

REPLY = (
    "<|Section-Header|><|100|><|50|><|900|><|100|><h2>Salads</h2>"
    "<|Table|><|100|><|120|><|900|><|400|>"
    "<table><tr><td>Green salad &amp; lemon<td>42"
    "<tr><td>Tomato salad<br>olive oil<td>38</table>"
    "<|Image|><|0|><|500|><|300|><|700|><img alt='a bowl'/>"
    "<|Text|><|100|><|800|><|900|><|850|><p>Grilled fish</p><p>64</p>"
    "<|im_end!>"
)
"""An invented page in Surya 2.5's compact format: a heading, a table
without its closing cell tags, a picture and a paragraph."""


@pytest.fixture
def server() -> Iterator[respx.MockRouter]:
    """The fake Surya server: routes added by each test."""
    with respx.mock(assert_all_called=False) as router:
        yield router


def rgb_png(width: int, height: int, colour: tuple[int, int, int]) -> bytes:
    """A PNG of one RGB colour."""
    raw = b"".join(b"\x00" + bytes(colour) * width for _ in range(height))

    def chunk(kind: bytes, data: bytes) -> bytes:
        body = kind + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body))

    header = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", header)
        + chunk(b"IDAT", zlib.compress(raw))
        + chunk(b"IEND", b"")
    )


def png_size(data: bytes) -> tuple[int, int]:
    """A PNG's width and height."""
    width, height = struct.unpack(">II", data[16:24])
    return width, height


def png_pixel(data: bytes, x: int, y: int) -> tuple[int, int, int]:
    """One pixel of an 8-bit RGB PNG whose rows all use filter 0."""
    width, _ = png_size(data)
    index, idat = 8, b""
    while index < len(data):
        (length,) = struct.unpack(">I", data[index : index + 4])
        kind = data[index + 4 : index + 8]
        if kind == b"IDAT":
            idat += data[index + 8 : index + 8 + length]
        index += 12 + length
    raw = zlib.decompress(idat)
    row = 1 + width * 3
    start = y * row + 1 + x * 3
    r, g, b = raw[start : start + 3]
    return r, g, b


PHOTO = rgb_png(300, 200, (200, 30, 40))
"""A small photograph: sent scaled up to 896 x 588."""


def completion(content: str, finish: str = "stop") -> httpx.Response:
    """llama-server's chat-completion answer."""
    return httpx.Response(
        200,
        json={
            "choices": [
                {
                    "message": {"role": "assistant", "content": content},
                    "finish_reason": finish,
                }
            ]
        },
    )


def sent(call: Any) -> dict[str, Any]:
    """The JSON body of one recorded request."""
    body: dict[str, Any] = json.loads(call.request.content)
    return body


def sent_picture(call: Any) -> bytes:
    """The PNG one recorded request carried."""
    url = sent(call)["messages"][0]["content"][0]["image_url"]["url"]
    prefix = "data:image/png;base64,"
    assert url.startswith(prefix)
    return base64.b64decode(url[len(prefix) :])


def reader(
    tesseract_answers: list[str | BaseException | None] | None = None,
    *,
    tesseract: bool = True,
    clock: Iterator[float] | None = None,
    timeout: float = 60.0,
) -> tuple[SuryaReader, FakeTesseract]:
    fake = FakeTesseract(list(tesseract_answers or []))
    times = clock
    return (
        SuryaReader(
            HttpSuryaServer(SERVER),
            timeout_seconds=timeout,
            tesseract=Tesseract("tesseract") if tesseract else None,
            runner=fake,
            clock=(lambda: next(times)) if times is not None else (lambda: 0.0),
        ),
        fake,
    )


# --- the scale-up ------------------------------------------------------------------


@pytest.mark.parametrize(
    ("size", "fitted"),
    [
        # Surya 0.24.0's own scale_to_fit, run on blank pictures of each size.
        ((300, 200), (308, 196)),
        ((3024, 4032), (2156, 2884)),
        ((10, 10), (224, 224)),
        ((1000, 3000), (1008, 2996)),
        ((4000, 100), (4004, 112)),
        ((900, 600), (896, 588)),
    ],
)
def test_fit_size_matches_surya_s_own_client(
    size: tuple[int, int], fitted: tuple[int, int]
) -> None:
    assert fit_size(*size) == fitted


def test_fit_size_leaves_an_empty_size_alone() -> None:
    assert fit_size(0, 10) == (0, 10)


def test_a_small_picture_is_scaled_up_before_it_is_fitted() -> None:
    # 3x (the cap): the short side 200 would need 12x to reach 2400.
    assert target_size(300, 200) == fit_size(900, 600) == (896, 588)
    # 1.5x: 1600 -> 2400.
    assert target_size(1600, 2000) == fit_size(2400, 3000)
    # A large photograph is not scaled up, only fitted.
    width, height = target_size(3024, 4032)
    assert (width, height) == (2156, 2884)
    assert width * height <= MAX_PIXELS


def test_prepare_scales_a_photo_up_in_colour() -> None:
    picture = prepare(PHOTO)

    assert picture is not None
    assert (picture.width, picture.height) == (896, 588)
    assert png_size(picture.png) == (896, 588)
    for x, y in ((0, 0), (448, 300), (895, 587)):
        r, g, b = png_pixel(picture.png, x, y)
        assert abs(r - 200) <= 2 and abs(g - 30) <= 2 and abs(b - 40) <= 2


def test_prepare_shrinks_a_large_photo_to_surya_s_size() -> None:
    picture = prepare(png(3024, 4032, colour_type=2, value=90))

    assert picture is not None
    assert (picture.width, picture.height) == (2156, 2884)
    assert png_pixel(picture.png, 1000, 1000) == (90, 90, 90)


def test_prepare_refuses_what_it_cannot_decode() -> None:
    assert prepare(b"RIFF\x00\x00\x00\x00WEBPVP8 ") is None
    assert prepare(b"not a picture") is None


def test_prepare_gives_none_when_pdfium_cannot_draw(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setattr(surya, "_render_colour", lambda *a, **k: None)

    assert prepare(PHOTO) is None


# --- Surya's blocks to lines -------------------------------------------------------


def test_html_lines_breaks_cells_rows_and_paragraphs() -> None:
    fragment = (
        "<table><tr><td>Shakshuka<td>48<tr><td>Labneh &amp; za&#39;atar<td>36"
        "</table><p>Served   with\nbread</p>line<br/>break<|box|><|1|><|2|><|3|><|4|>"
    )

    assert html_lines(fragment) == [
        "Shakshuka",
        "48",
        "Labneh & za'atar",
        "36",
        "Served with",
        "bread",
        "line",
        "break",
    ]


def test_html_lines_of_nothing() -> None:
    assert html_lines("") == []
    assert html_lines("<p> </p><br>") == []


def test_strip_end_marker_and_fence() -> None:
    assert strip_end_marker("<p>a</p><|im_end!>  ") == "<p>a</p>"
    assert strip_end_marker("<p>a</p><|endoftext|>") == "<p>a</p>"
    assert strip_end_marker("```html\n<p>a</p>\n```") == "<p>a</p>"
    assert strip_end_marker("<p>a</p>") == "<p>a</p>"


def test_blocks_of_a_compact_reply_in_reading_order() -> None:
    blocks = blocks_of(REPLY, 1000, 2000)

    assert blocks == [
        SuryaBlock(("Salads",), 100.0, 100.0, 900.0, 200.0, "section-header"),
        SuryaBlock(
            ("Green salad & lemon", "42", "Tomato salad", "olive oil", "38"),
            100.0,
            240.0,
            900.0,
            800.0,
            "table",
        ),
        SuryaBlock(("Grilled fish", "64"), 100.0, 1600.0, 900.0, 1700.0, "text"),
    ]


def test_blocks_of_the_div_form_and_text_before_any_header() -> None:
    reply = (
        "Café Invented\n"
        '<div data-label="Text" data-bbox="900 0 100 500"><p>Hummus</p></div>\n'
        "<div data-bbox='1 2 3' data-label='Text'><p>Falafel</p></div>"
        '<div data-label="Figure" data-bbox="0 0 10 10"><p>logo</p></div>'
        '<div data-label="Text" data-bbox="0 0 2000 x"><p>Pita</p></div>'
    )

    blocks = blocks_of(reply, 200, 100)

    assert blocks == [
        SuryaBlock(("Café Invented",)),
        SuryaBlock(("Hummus",), 20.0, 0.0, 180.0, 50.0, "text"),
        SuryaBlock(("Falafel",), label="text"),
        SuryaBlock(("Pita",), label="text"),
    ]


def test_blocks_of_clamps_a_box_past_the_page() -> None:
    (block,) = blocks_of("<|Text|><|0|><|0|><|1200|><|9999|>Soup", 100, 100)

    assert (block.x0, block.y0, block.x1, block.y1) == (0.0, 0.0, 100.0, 100.0)


def test_blocks_of_drops_empty_blocks_and_empty_replies() -> None:
    assert blocks_of("", 100, 100) == []
    assert blocks_of("<|im_end!>", 100, 100) == []
    assert blocks_of("<|Text|><|0|><|0|><|10|><|10|><p> </p>", 100, 100) == []


def test_request_payload_is_surya_s_full_page_request() -> None:
    picture = surya.Picture(b"PNG", 28, 28)

    payload = request_payload(picture)

    assert payload == {
        "model": MODEL,
        "messages": [
            {
                "role": "user",
                "content": [
                    {
                        "type": "image_url",
                        "image_url": {"url": "data:image/png;base64,UE5H"},
                    },
                    {"type": "text", "text": FULL_PAGE_PROMPT},
                ],
            }
        ],
        "max_tokens": MAX_TOKENS,
        "temperature": 0.0,
        "top_p": 0.1,
    }
    assert request_payload(picture, retry=True)["stop"] == ["<|im_end!>"]


# --- the reader over a fake server -------------------------------------------------


def test_a_picture_comes_back_as_lines_in_reading_order_scaled_up_first(
    server: respx.MockRouter,
) -> None:
    route = server.post(COMPLETIONS).mock(return_value=completion(REPLY))
    surya_reader, fake = reader()

    read = surya_reader.read(3, PHOTO)

    assert route.call_count == 1
    body = sent(route.calls[0])
    assert body["messages"][0]["content"][1]["text"] == FULL_PAGE_PROMPT
    assert "stop" not in body
    assert png_size(sent_picture(route.calls[0])) == (896, 588)
    assert read.outcome == "surya"
    assert read.attempts == 1
    page = read.page
    assert (page.page, page.width, page.height, page.partly_read) == (
        3,
        896.0,
        588.0,
        False,
    )
    assert page.lines() == [
        "Salads",
        "Green salad & lemon",
        "42",
        "Tomato salad",
        "olive oil",
        "38",
        "Grilled fish",
        "64",
    ]
    assert page.blocks[0].x0 == pytest.approx(89.6)
    assert not any(block.from_tesseract for block in page.blocks)
    assert fake.calls == []


def test_a_rejected_request_is_retried_once_asking_to_stop_at_the_marker(
    server: respx.MockRouter,
) -> None:
    route = server.post(COMPLETIONS).mock(
        side_effect=[
            httpx.Response(500, json={"error": {"message": "peg-native format"}}),
            completion(REPLY),
        ]
    )
    surya_reader, fake = reader()

    read = surya_reader.read(1, PHOTO)

    assert route.call_count == 2
    assert "stop" not in sent(route.calls[0])
    assert sent(route.calls[1])["stop"] == ["<|im_end!>"]
    assert read.outcome == "surya"
    assert read.attempts == 2
    assert read.page.partly_read is False
    assert read.page.lines()[0] == "Salads"
    assert fake.calls == []
    assert surya_reader.counters.snapshot()["retries"] == 1


def test_a_page_rejected_twice_is_read_by_tesseract_and_marked_partly_read(
    server: respx.MockRouter,
) -> None:
    route = server.post(COMPLETIONS).mock(return_value=httpx.Response(500))
    words = ocr_line("Grilled fish 64", 30, 40, 1) + ocr_line_rtl(
        "סלט ירוק 42", 850, 120, 2
    )
    surya_reader, fake = reader([tsv(words)])

    read = surya_reader.read(2, PHOTO)

    assert route.call_count == 2
    assert len(fake.calls) == 1
    assert read.outcome == "tesseract"
    assert read.attempts == 2
    page = read.page
    assert page.partly_read is True
    assert (page.width, page.height) == (896.0, 588.0)
    assert page.lines() == ["Grilled fish 64", "סלט ירוק 42"]
    assert all(block.from_tesseract for block in page.blocks)
    # Tesseract read the 900 x 600 grey picture; boxes are in the 896 x 588
    # one Surya was sent.
    first = page.blocks[0]
    assert first.x0 == pytest.approx(30 * 896 / 900)
    assert first.y0 == pytest.approx(40 * 588 / 600)


def test_a_rejected_page_with_no_tesseract_is_unread_never_silently(
    server: respx.MockRouter,
) -> None:
    server.post(COMPLETIONS).mock(return_value=httpx.Response(503))
    surya_reader, _ = reader(tesseract=False)

    read = surya_reader.read(1, PHOTO)

    assert read.outcome == "unread"
    assert read.page.blocks == ()
    assert read.page.partly_read is True
    assert surya_reader.counters.snapshot()["pages"]["unread"] == 1


def test_tesseract_failing_too_leaves_the_page_unread(server: respx.MockRouter) -> None:
    server.post(COMPLETIONS).mock(return_value=httpx.Response(500))
    surya_reader, fake = reader([None])

    read = surya_reader.read(1, PHOTO)

    assert len(fake.calls) == 1
    assert read.outcome == "unread"
    assert read.page.partly_read is True


def test_a_timeout_goes_to_tesseract_without_a_retry(server: respx.MockRouter) -> None:
    route = server.post(COMPLETIONS).mock(side_effect=httpx.ReadTimeout("slow"))
    surya_reader, fake = reader([tsv(ocr_line("Soup 30", 10, 10, 1))])

    read = surya_reader.read(1, PHOTO)

    assert route.call_count == 1
    assert read.outcome == "tesseract"
    assert read.attempts == 1
    assert read.page.lines() == ["Soup 30"]
    assert read.page.partly_read is True


def test_no_retry_once_the_page_s_time_is_spent(server: respx.MockRouter) -> None:
    route = server.post(COMPLETIONS).mock(return_value=httpx.Response(500))
    surya_reader, _ = reader(
        [tsv(ocr_line("Soup 30", 10, 10, 1))], clock=iter([0.0, 61.0]), timeout=60.0
    )

    read = surya_reader.read(1, PHOTO)

    assert route.call_count == 1
    assert read.outcome == "tesseract"


def test_the_retry_gets_only_the_time_left(monkeypatch: pytest.MonkeyPatch) -> None:
    timeouts: list[float] = []

    def complete(self: HttpSuryaServer, payload: dict[str, Any], timeout: float) -> Any:
        timeouts.append(timeout)
        return Rejected(500) if len(timeouts) == 1 else Completion("<p>Soup</p>")

    monkeypatch.setattr(HttpSuryaServer, "complete", complete)
    surya_reader, _ = reader(clock=iter([100.0, 145.0]), timeout=60.0)

    read = surya_reader.read(1, PHOTO)

    assert timeouts == [60.0, 15.0]
    assert read.page.lines() == ["Soup"]


def test_a_reply_cut_at_the_token_limit_keeps_what_it_read(
    server: respx.MockRouter,
) -> None:
    server.post(COMPLETIONS).mock(
        return_value=completion("<|Text|><|0|><|0|><|500|><|500|><p>Soup", "length")
    )
    surya_reader, fake = reader()

    read = surya_reader.read(1, PHOTO)

    assert read.outcome == "truncated"
    assert read.page.partly_read is True
    assert read.page.lines() == ["Soup"]
    assert fake.calls == []


@pytest.mark.parametrize(
    "answer",
    [
        httpx.Response(200, text="not json"),
        httpx.Response(200, json={"choices": []}),
        httpx.Response(200, json={"choices": [{"message": {"content": 7}}]}),
        httpx.ConnectError("refused"),
    ],
)
def test_an_answer_that_is_not_a_completion_counts_as_rejected(
    answer: Any, server: respx.MockRouter
) -> None:
    route = server.post(COMPLETIONS).mock(
        side_effect=[answer, completion("<p>Tea</p>")]
    )
    surya_reader, _ = reader()

    read = surya_reader.read(1, PHOTO)

    assert route.call_count == 2
    assert read.page.lines() == ["Tea"]


def test_an_empty_completion_is_a_blank_page(server: respx.MockRouter) -> None:
    server.post(COMPLETIONS).mock(
        return_value=httpx.Response(
            200, json={"choices": [{"message": {"content": None}, "finish_reason": 1}]}
        )
    )
    surya_reader, _ = reader()

    read = surya_reader.read(1, PHOTO)

    assert read.outcome == "surya"
    assert read.page.blocks == ()
    assert read.page.partly_read is False


def test_a_picture_surya_cannot_take_goes_to_tesseract_unsent(
    server: respx.MockRouter,
) -> None:
    route = server.post(COMPLETIONS).mock(return_value=completion(REPLY))
    webp = b"RIFF\x00\x00\x00\x00WEBPVP8 "
    surya_reader, fake = reader([tsv(ocr_line("Tea 12", 10, 10, 1))])

    read = surya_reader.read(1, webp)

    assert route.call_count == 0
    assert read.attempts == 0
    assert read.outcome == "tesseract"
    assert read.page.lines() == ["Tea 12"]
    # No picture was sent, so the boxes are Tesseract's own pixels.
    assert read.page.width == pytest.approx(read.page.blocks[0].x1)


def test_a_failure_inside_the_reader_never_raises(
    monkeypatch: pytest.MonkeyPatch, server: respx.MockRouter
) -> None:
    server.post(COMPLETIONS).mock(return_value=completion(REPLY))

    def boom(*_: Any, **__: Any) -> Any:
        raise RuntimeError("bug")

    surya_reader, _ = reader(tesseract=False)
    monkeypatch.setattr(surya, "blocks_of", boom)
    assert surya_reader.read(1, PHOTO).outcome == "unread"

    monkeypatch.setattr(surya, "prepare", boom)
    assert surya_reader.read(1, PHOTO).attempts == 0


def test_the_loop_guard_runs_on_every_page_and_is_counted(
    server: respx.MockRouter,
) -> None:
    loop = "<|Text|><|0|><|0|><|1000|><|1000|>" + "<p>Chocolate cake</p>" * 10
    server.post(COMPLETIONS).mock(
        side_effect=[completion(loop), httpx.Response(500), httpx.Response(500)]
    )
    surya_reader, _ = reader([tsv(ocr_line("Chocolate cake", 10, 10, 1) * 1)])

    first = surya_reader.read(1, PHOTO)
    second = surya_reader.read(2, PHOTO)

    assert first.page.lines() == ["Chocolate cake"] * 3
    assert first.lines_removed == 7
    assert second.outcome == "tesseract"
    assert surya_reader.counters.snapshot() == {
        "pages": {"surya": 1, "truncated": 0, "tesseract": 1, "unread": 0},
        "requests": 3,
        "retries": 1,
        "loop_guard_lines_removed": 7,
        "loop_guard_lines_shortened": 0,
        "skipped_too_small": 0,
        "skipped_no_text": 0,
    }


def test_the_server_object_s_replies(server: respx.MockRouter) -> None:
    server.post(COMPLETIONS).mock(
        side_effect=[
            completion("<p>a</p>", "length"),
            httpx.Response(429),
            httpx.ConnectTimeout("slow"),
        ]
    )
    server = HttpSuryaServer(SERVER + "/v1/")

    assert server.complete({}, 5) == Completion("<p>a</p>", "length")
    assert server.complete({}, 5) == Rejected(429)
    assert server.complete({}, 5) == TimedOut()


# --- lines to dishes, through the paste parser --------------------------------------


def test_surya_pages_become_dishes_through_the_paste_parser() -> None:
    pages = [
        SuryaPage(
            1,
            100.0,
            100.0,
            (
                SuryaBlock(("Salads:",)),
                SuryaBlock(("Green salad 42", "Lettuce, lemon, olive oil")),
            ),
        ),
        SuryaPage(2, 100.0, 100.0, (SuryaBlock(("Grilled fish 64",)),)),
    ]

    assert surya_text(pages) == (
        "Salads:\n\nGreen salad 42\nLettuce, lemon, olive oil\n\nGrilled fish 64"
    )
    menu = surya_menu(pages, now="2026-12-07T10:00:00.000")

    assert menu is not None
    names = [dish.name for category in menu.categories for dish in category.dishes]
    assert "Grilled fish" in names
    assert any(name.startswith("Green salad") for name in names)
    assert menu.venue_ref.source == "scan"


def test_no_dish_is_no_menu() -> None:
    assert surya_menu([], now="2026-12-07T10:00:00.000") is None
