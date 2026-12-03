"""Tests for the OCR evaluation tools (#505): ``tools/ocr_eval.py``'s text
clean-up, comparison, matching and scoring, and ``tools/ocr_read.py``'s
reader names, threshold and HTML-to-text helpers, and the served reader's
helpers (#506). Only pure helpers are tested, on synthetic text and pages:
no OCR engine, no bundle, no file from ``ml/``."""

import json
from collections import Counter
from pathlib import Path

import pytest

from app.reading import images
from app.reading.reader import PageReader
from tests.reading_support import TextLine, png, text_pdf
from tools.ocr_eval import (
    PASTED_CATEGORY,
    ParsedDish,
    TruthDish,
    TruthMenu,
    UnitScore,
    clean_ocr,
    grey_png,
    is_merged,
    is_reversed,
    join_descriptions,
    junk_kind,
    load_truths,
    main,
    match_dishes,
    normalise,
    parse_text,
    partial_similarity,
    reflow_prices,
    reverse_hebrew_words,
    score_unit,
    served_dishes,
    shrink_picture,
    similarity,
    truth_from_json,
    truth_lines,
    unit_bytes,
)
from tools.ocr_read import (
    TessReader,
    html_lines,
    otsu,
    parse_tess_name,
    read_units,
    rows_text,
    selected,
    surya_text,
    tess_names,
    tsv_lines,
    unix_lines,
)

RLM = "\u200f"
LRM = "\u200e"


def _menu(*dishes: TruthDish, categories: tuple[str, ...] = ()) -> TruthMenu:
    return TruthMenu(
        id="m", language="he", kind="pdf-page", dishes=dishes, categories=categories
    )


# --- text ---------------------------------------------------------------------


def test_clean_ocr_drops_bidi_marks_and_squeezes_spaces() -> None:
    text = f"{RLM}סלט ירוק   42\n{LRM}Grilled\u00a0 fish  {RLM}"
    assert clean_ocr(text) == "סלט ירוק 42\nGrilled fish"


def test_normalise_strips_marks_niqqud_case_and_punctuation() -> None:
    assert normalise(f"{RLM}Caesar-Salad!") == "caesar salad"
    assert normalise("ש\u05b8\u05c1לו\u05b9ם, עולם") == "שלום עולם"
    assert normalise("ＡＢ") == "ab"  # NFKC folds full-width letters


def test_similarity_is_one_for_equal_text_and_ignores_word_order() -> None:
    assert similarity("Grilled fish", "grilled  FISH.") == 1.0
    assert similarity("fish grilled", "grilled fish") == 1.0
    assert similarity("", "") == 1.0
    assert similarity("fish", "") == 0.0
    assert similarity("grilled fish", "chocolate cake") < 0.5


def test_partial_similarity_finds_a_name_inside_a_longer_line() -> None:
    line = "סלט ירוק עגבניות מלפפון ובצל 42"
    assert partial_similarity("סלט ירוק", line) == 1.0
    assert partial_similarity("עוגת שוקולד", line) < 0.8
    assert partial_similarity("", line) == 0.0
    assert partial_similarity("סלט", "") == 0.0


def test_reverse_hebrew_words_undoes_visual_order() -> None:
    assert reverse_hebrew_words("קורי טלס") == "סלט ירוק"
    assert reverse_hebrew_words("42 abc") == "abc 42"


def test_reflow_prices_moves_a_lone_price_to_its_dish_name() -> None:
    text = "\n".join(
        [
            "סלט ירוק",
            "עגבניות, מלפפון",
            "42",
            "Grilled fish",
            "lemon and herbs",
            "₪ 88",
            "",
            "15 / 25",
            "Soup",
        ]
    )
    assert reflow_prices(text).splitlines() == [
        "סלט ירוק 42",
        "עגבניות, מלפפון",
        "Grilled fish ₪ 88",
        "lemon and herbs",
        "",
        "15 / 25",
        "Soup",
    ]


def test_reflow_prices_leaves_a_line_with_words_and_a_number() -> None:
    text = "Steak\n300 gram sirloin\nWine 2024"
    assert reflow_prices(text) == text


def test_join_descriptions_joins_wrapped_lines_after_a_priced_line() -> None:
    text = "\n".join(
        [
            "Starters",
            "Grilled fish 88",
            "lemon, herbs",
            "and olive oil",
            "Mains",
            "Steak 120",
            "",
            "Opening hours",
            "Soup ₪ 30 tomato",
            "basil",
        ]
    )
    assert join_descriptions(text).splitlines() == [
        "Starters",
        "Grilled fish 88",
        "lemon, herbs and olive oil",
        "Mains",
        "Steak 120",
        "",
        "Opening hours",
        "Soup ₪ 30 tomato",
        "basil",
    ]


def test_joined_wrapped_descriptions_make_a_hebrew_paste_priced() -> None:
    text = "\n".join(
        [
            "סלט ירוק 42",
            "עגבניות, מלפפון,",
            "בצל סגול",
            "ושמן זית",
            "דג על הגריל 88",
            "לימון, עשבים",
            "שום קונפי",
            "ופלפל",
            "מרק 30",
            "ירקות העונה",
            "ולחם",
        ]
    )
    loose = parse_text(text)  # 3 priced lines, 8 unpriced: not a priced paste
    assert len(loose) == 11  # every line a dish
    assert [(d.name, d.description) for d in parse_text(join_descriptions(text))] == [
        ("סלט ירוק", "עגבניות, מלפפון, בצל סגול ושמן זית"),
        ("דג על הגריל", "לימון, עשבים שום קונפי ופלפל"),
        ("מרק", "ירקות העונה ולחם"),
    ]


def test_reflowed_prices_let_the_parser_attach_hebrew_descriptions() -> None:
    text = (
        "סלט ירוק\nעגבניות ומלפפון\n42\nדג על הגריל\nלימון ועשבים\n88\nמרק\nירקות\n30"
    )
    loose = parse_text(text)
    assert len(loose) == 6  # each description read as a dish of its own
    reflowed = parse_text(reflow_prices(text))
    assert [(d.name, d.description) for d in reflowed] == [
        ("סלט ירוק", "עגבניות ומלפפון"),
        ("דג על הגריל", "לימון ועשבים"),
        ("מרק", "ירקות"),
    ]


# --- truth --------------------------------------------------------------------


def _truth_document() -> dict[str, object]:
    return {
        "menu": "base",
        "language": "he",
        "kind": "pdf-page",
        "categories": [
            {
                "name": PASTED_CATEGORY,
                "dishes": [{"name": "לחם", "description": ""}],
            },
            {
                "name": "סלטים",
                "alt_name": "Salads",
                "dishes": [
                    {
                        "name": "סלט ירוק",
                        "alt_name": "Green salad",
                        "description": "עגבניות",
                        "alt_description": "tomatoes",
                    }
                ],
            },
        ],
    }


def test_truth_from_json_reads_dishes_headings_and_second_language() -> None:
    menu = truth_from_json(_truth_document(), {})
    assert menu.id == "base"
    assert menu.categories == ("סלטים", "Salads")
    salad = menu.dishes[1]
    assert salad.names() == ["סלט ירוק", "Green salad", "סלט ירוק Green salad"]
    assert salad.descriptions() == ["עגבניות", "tomatoes", "עגבניות tomatoes"]
    assert menu.dishes[0].descriptions() == []


def test_truth_from_json_same_as_reuses_another_menus_dishes() -> None:
    copy = {"menu": "SYNTH_base", "same_as": "base", "kind": "synthetic-photo"}
    menu = truth_from_json(copy, {"base": _truth_document()})
    assert menu.id == "SYNTH_base"
    assert menu.kind == "synthetic-photo"
    assert menu.language == "he"
    assert len(menu.dishes) == 2


def test_load_truths_reads_a_folder_sorted_by_menu(tmp_path: Path) -> None:
    (tmp_path / "b.json").write_text(json.dumps(_truth_document()), "utf-8")
    copy = {"menu": "a_copy", "same_as": "base"}
    (tmp_path / "a.json").write_text(json.dumps(copy), "utf-8")
    assert [m.id for m in load_truths(tmp_path)] == ["a_copy", "base"]


def test_truth_lines_gives_headings_priced_names_and_descriptions() -> None:
    menu = truth_from_json(_truth_document(), {})
    assert truth_lines(menu).splitlines() == [
        "לחם 50",
        "",
        "סלטים:",
        "סלט ירוק 50",
        "עגבניות",
    ]
    assert truth_lines(menu, descriptions=False).splitlines()[-1] == "סלט ירוק 50"


def test_truth_lines_parse_back_to_the_truth() -> None:
    menu = _menu(
        TruthDish("סלטים", "סלט ירוק", "עגבניות ומלפפון"),
        TruthDish("סלטים", "סלט יווני", "פטה וזיתים"),
        TruthDish("עיקריות", "דג על הגריל", "לימון ועשבים"),
        TruthDish("עיקריות", "סטייק", ""),
    )
    parsed = parse_text(truth_lines(menu))
    assert [(d.category, d.name, d.description) for d in parsed] == [
        (d.category, d.name, d.description) for d in menu.dishes
    ]


# --- matching -----------------------------------------------------------------


def test_match_dishes_pairs_named_then_contained_one_to_one() -> None:
    truth = [
        TruthDish("c", "Grilled fish", "lemon"),
        TruthDish("c", "Green salad", ""),
        TruthDish("c", "Chocolate cake", ""),
    ]
    parsed = [
        ParsedDish("c", "Grilled fsh", ""),
        ParsedDish("c", "Green salad tomatoes cucumber 42", ""),
        ParsedDish("c", "Grilled fish", ""),
    ]
    matches = match_dishes(truth, parsed)
    assert [(m.truth, m.parsed, m.how) for m in matches] == [
        (0, 2, "named"),
        (1, 1, "contained"),
    ]


def test_match_dishes_accepts_the_second_language() -> None:
    truth = [TruthDish("c", "סלט ירוק", "", alt_name="Green salad")]
    matches = match_dishes(truth, [ParsedDish("c", "GREEN SALAD", "")])
    assert [(m.truth, m.parsed) for m in matches] == [(0, 0)]


def test_junk_kind_sorts_unmatched_lines() -> None:
    menu = _menu(
        TruthDish("Salads", "Green salad", "tomatoes cucumber and red onion"),
        categories=("Salads",),
    )
    assert junk_kind(ParsedDish("c", "42 ₪", ""), menu) == "no_words"
    assert junk_kind(ParsedDish("c", "a b", ""), menu) == "no_words"
    assert junk_kind(ParsedDish("c", "SALADS", ""), menu) == "heading"
    assert junk_kind(ParsedDish("c", "cucumber and red onion", ""), menu) == (
        "description"
    )
    assert junk_kind(ParsedDish("c", "opening hours daily", ""), menu) == "other"


def test_is_merged_needs_two_distinct_long_names() -> None:
    menu = _menu(
        TruthDish("c", "Grilled fish", ""),
        TruthDish("c", "Green salad", ""),
        TruthDish("c", "Tea", ""),
    )
    assert is_merged(ParsedDish("c", "Grilled fish 88 Green salad 42", ""), menu)
    assert not is_merged(ParsedDish("c", "Grilled fish 88 Tea 12", ""), menu)
    assert not is_merged(ParsedDish("c", "Grilled fish", ""), menu)


def test_score_unit_counts_matches_descriptions_junk_and_verdicts() -> None:
    menu = _menu(
        TruthDish("c", "Grilled fish", "lemon and herbs"),
        TruthDish("c", "Green salad", "tomatoes and cucumber"),
        TruthDish("c", "Pasta", ""),
        TruthDish("c", "Steak", ""),
    )
    parsed = [
        ParsedDish("c", "Grilled fish", "lemon and herbs"),
        ParsedDish("c", "Green salad", ""),
        ParsedDish("c", "tomatoes and cucumber", ""),
        ParsedDish("c", "Pasta", ""),
        ParsedDish("c", "Steak", ""),
    ]
    truth_verdicts = ["orderAsIs", "orderAsIs", "nonKeto", "orderAsIs"]
    parsed_verdicts = ["orderAsIs", "modifiable", "notADish", "orderAsIs", "nonKeto"]
    score, matches = score_unit(menu, parsed, truth_verdicts, parsed_verdicts)
    assert len(matches) == 4
    assert (score.truth, score.parsed, score.recovered) == (4, 5, 4)
    assert (score.named, score.exact) == (4, 4)
    assert (score.with_description, score.description_attached) == (2, 1)
    assert score.junk == Counter({"description": 1})
    assert score.junk_shown == 0  # Keton left the cut-off description out
    shown, _ = score_unit(
        menu, parsed, truth_verdicts, [*parsed_verdicts[:2], "modifiable", "x", "y"]
    )
    assert shown.junk_shown == 1
    assert score.keton_same == 1  # grilled fish only
    assert score.keton_red_to_green == 1  # pasta read as order-as-is
    assert score.keton_lost_green == 2  # salad and steak lost their green


def test_score_unit_marks_reversed_hebrew_and_does_not_match_it() -> None:
    menu = _menu(TruthDish("c", "סלט ירוק עם עגבניות", ""))
    parsed = [
        ParsedDish("c", reverse_hebrew_words("סלט ירוק עם עגבניות"), ""),
        ParsedDish("c", "Green salad", ""),
    ]
    assert is_reversed(parsed[0], menu)
    assert not is_reversed(parsed[1], menu)
    score, _ = score_unit(menu, parsed, ["orderAsIs"], ["orderAsIs", "orderAsIs"])
    assert (score.reversed, score.recovered) == (1, 0)


def test_unit_score_add_and_as_dict() -> None:
    total = UnitScore()
    total.add(UnitScore(truth=3, named=2, contained=1, junk=Counter(other=2)))
    total.add(UnitScore(truth=1, keton_same=1, junk=Counter(other=1, heading=1)))
    report = total.as_dict()
    assert report["truth"] == 4
    assert report["recovered"] == 3
    assert report["junk"] == 4
    assert report["junk_kinds"] == {"other": 3, "heading": 1}
    assert report["keton_same"] == 1


# --- ocr_read -----------------------------------------------------------------


def test_parse_tess_name_round_trips_every_reader_name() -> None:
    names = tess_names(["fast", "best"])
    assert len(names) == 2 * 2 * 4 * 3
    assert parse_tess_name("tess-best-heb+eng-psm6-up") == TessReader(
        model="best", langs="heb+eng", psm=6, prep="up"
    )
    assert all(parse_tess_name(name) is not None for name in names)
    rows = tess_names(["fast"], rows=True)
    assert rows[0] == "tess-fast-heb+eng-psm3-raw-rows"
    assert parse_tess_name(rows[0]) == TessReader(
        model="fast", langs="heb+eng", psm=3, prep="raw", rows=True
    )


@pytest.mark.parametrize(
    "name",
    ["layer-pypdf", "tess-best-heb-6-up", "tess-best-heb-psmx-up", "tess-a-b-psm6-z"],
)
def test_parse_tess_name_refuses_other_names(name: str) -> None:
    assert parse_tess_name(name) is None


def test_selected_takes_names_or_prefixes() -> None:
    names = ["layer-pypdf", "layer-pdfium", "tess-fast-eng-psm6-up"]
    assert selected(names, None) == names
    assert selected(names, "layer-") == names[:2]
    assert selected(names, "layer-pdfium, tess-fast") == names[1:]


def test_otsu_splits_a_two_peak_histogram_between_the_peaks() -> None:
    histogram = [0] * 256
    histogram[40] = 500
    histogram[210] = 300
    assert 40 <= otsu(histogram) < 210
    assert otsu([0] * 256) == 127


def test_html_lines_breaks_blocks_cells_and_decodes_entities() -> None:
    html = (
        "<p>Grilled fish<br/>lemon &amp; herbs</p>"
        "<table><tr><td>Green salad</td><td>42</td></tr></table><h2> Soups </h2>"
    )
    assert html_lines(html) == [
        "Grilled fish",
        "lemon & herbs",
        "Green salad",
        "42",
        "Soups",
    ]


def test_surya_text_joins_blocks_with_a_blank_line() -> None:
    assert surya_text(["<p>Soups</p>", "", "<p>Tomato<br>soup</p>"]) == (
        "Soups\n\nTomato\nsoup"
    )


def test_unix_lines_keeps_one_line_end_per_line() -> None:
    # Windows Tesseract output: CRLF line ends, a blank line between blocks.
    assert unix_lines("Soup 30\r\nTomato\r\n\r\nSalad\rGreen") == (
        "Soup 30\nTomato\n\nSalad\nGreen"
    )


def test_read_units_resolves_paths_from_the_manifest_folder(tmp_path: Path) -> None:
    manifest = tmp_path / "units.json"
    manifest.write_text(
        json.dumps(
            [
                {"id": "a", "path": "in/a.pdf", "pages": [2], "lang": "en"},
                {"id": "b", "path": "in/b.jpg"},
            ]
        ),
        "utf-8",
    )
    a, b = read_units(manifest)
    assert a.path == tmp_path / "in" / "a.pdf"
    assert (a.pages, a.lang, a.is_pdf) == ((2,), "en", True)
    assert (b.pages, b.lang, b.is_pdf) == (None, "he", False)


_TSV_HEADER = "\t".join(
    "level page_num block_num par_num line_num word_num".split()
    + "left top width height conf text".split()
)


def _word(block: int, line: int, left: int, top: int, text: str) -> str:
    """A TSV word row 20 px high and 10 px wide per letter."""
    cells = [5, 1, block, 1, line, 1, left, top, 10 * len(text), 20, 90, text]
    return "\t".join(str(cell) for cell in cells)


def test_tsv_lines_groups_words_by_line_and_unions_their_boxes() -> None:
    page = "\t".join(["4", "1", "1", "1", "1", "0", "0", "0", "500", "20", "-1", ""])
    tsv = "\n".join(
        [
            _TSV_HEADER,
            page,
            _word(1, 1, 100, 10, "Grilled"),
            _word(1, 1, 180, 12, "fish"),
            _word(1, 2, 100, 40, " "),
            _word(1, 2, 100, 40, f"{RLM}lemon"),
        ]
    )
    first, second = tsv_lines(tsv)
    assert (first.text, first.left, first.top, first.right, first.bottom) == (
        "Grilled fish",
        100,
        10,
        220,
        32,
    )
    assert second.text == "lemon"


def test_rows_text_moves_a_price_column_onto_its_rows() -> None:
    # Block 1: two dishes, a name and a description each. Block 2: a column
    # of prices level with the names, and one price level with nothing.
    tsv = "\n".join(
        [
            _TSV_HEADER,
            _word(1, 1, 100, 10, "Grilled fish"),
            _word(1, 2, 100, 40, "lemon and herbs"),
            _word(1, 3, 100, 70, "Green salad"),
            _word(1, 4, 100, 100, "tomatoes"),
            _word(2, 1, 400, 12, "88"),
            _word(2, 2, 400, 72, "42"),
            _word(2, 3, 400, 300, "15"),
        ]
    )
    assert rows_text(tsv).splitlines() == [
        "Grilled fish 88",
        "lemon and herbs",
        "Green salad 42",
        "tomatoes",
        "15",
    ]


def test_rows_text_does_not_join_lines_of_one_column() -> None:
    lines = [_TSV_HEADER, _word(1, 1, 100, 10, "Soup"), _word(1, 2, 100, 40, "30")]
    assert rows_text("\n".join(lines)).splitlines() == ["Soup", "30"]


# --- the served reader (#506) ---------------------------------------------------


def test_grey_png_is_a_png_the_reader_can_wrap() -> None:
    data = grey_png(3, 2, bytes([0, 128, 255, 255, 128, 0]))

    wrapped = images.image_pdf(data)

    assert images.sniff(data) == "png"
    assert wrapped is not None and (wrapped.width, wrapped.height) == (3, 2)


def test_a_picture_is_shrunk_to_its_long_edge_and_a_pdf_is_not() -> None:
    shrunk = shrink_picture(png(400, 200, colour_type=2), 100)
    document = text_pdf([[TextLine("Grilled salmon", 72, 100)]])

    wrapped = images.image_pdf(shrunk)
    assert wrapped is not None
    assert (wrapped.width, wrapped.height) == (100, 50)
    assert shrink_picture(png(40, 20), 100) != b""
    assert shrink_picture(document, 100) == document


def test_a_unit_is_its_picture_or_its_listed_pdf_pages(tmp_path: Path) -> None:
    lines = [
        [TextLine(f"Page {n} grilled salmon with butter", 72, 100)] for n in (1, 2, 3)
    ]
    (tmp_path / "menu.pdf").write_bytes(text_pdf(lines))
    (tmp_path / "photo.png").write_bytes(png(10, 10))

    picked = unit_bytes(tmp_path, {"path": "menu.pdf", "pages": [2, 3]})
    whole = unit_bytes(tmp_path, {"path": "photo.png"})

    dishes = served_dishes(picked, PageReader(tesseract=None))
    assert [dish.name for dish in dishes] == [
        "Page 2 grilled salmon with butter",
        "Page 3 grilled salmon with butter",
    ]
    assert whole == png(10, 10)
    assert served_dishes(whole, PageReader(tesseract=None)) == []


@pytest.mark.parametrize(
    "argv",
    [["--served"], []],
    ids=["served_without_units", "texts_missing"],
)
def test_a_run_without_its_inputs_is_a_usage_error(
    tmp_path: Path, argv: list[str]
) -> None:
    common = ["--truth", str(tmp_path), "--bundle", str(tmp_path)]

    assert main([*common, *argv]) == 2
