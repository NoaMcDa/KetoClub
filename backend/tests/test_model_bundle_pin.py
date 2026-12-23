"""Tests for the bundle pin (#520): ``app.model.bundle_pin`` and its use at
startup, before the bundle loads.

Every bundle is the stand-in of ``tests/keton_bundle.py``, sealed so its
card records the real checksums of its graph and tokenizer.
"""

import asyncio
import hashlib
import json
import logging
from collections.abc import Iterator
from pathlib import Path
from typing import Any

import pytest
import respx
from fastapi.testclient import TestClient

from app.config import Settings
from app.main import create_app
from app.model import bundle_pin as pin_module
from app.model.bundle_pin import (
    BundlePin,
    BundleRejection,
    bundle_pin,
    check_card,
    verify_bundle,
)
from app.model.runtime import BundleError, load_bundle, open_bundle
from app.model.runtime_state import KETON_OFF, ModelNotConfigured, ModelReady
from tests.analysis_support import (
    GOOGLE_HOST,
    HEADERS,
    client,
    keton_settings,
    steak_and_salad_menu,
)
from tests.constants import settings_with
from tests.keton_bundle import build_bundle, seal_bundle

# These menus are English and their subject is not the menu's language:
# served as if an engine answered English (D40, ``conftest.english_served``).
pytestmark = pytest.mark.usefixtures("english_served")


@pytest.fixture
def sealed(tmp_path: Path) -> tuple[Path, BundlePin]:
    """A sealed stand-in bundle and the pin that matches it."""
    folder = build_bundle(tmp_path / "keton-0.4")
    return folder, BundlePin(card_sha256=seal_bundle(folder), version="0.4")


@pytest.fixture
def hashed(monkeypatch: pytest.MonkeyPatch) -> list[str]:
    """The name of every file hashed, in order."""
    names: list[str] = []
    real = pin_module.sha256_file

    def recording(path: Path) -> str:
        names.append(path.name)
        return real(path)

    monkeypatch.setattr(pin_module, "sha256_file", recording)
    return names


def _card(folder: Path) -> dict[str, Any]:
    card: dict[str, Any] = json.loads(
        (folder / "model_card.json").read_text(encoding="utf-8")
    )
    return card


def _write_card(folder: Path, card: dict[str, Any]) -> str:
    data = json.dumps(card).encode("utf-8")
    (folder / "model_card.json").write_bytes(data)
    return hashlib.sha256(data).hexdigest()


# --- the pin ----------------------------------------------------------------


def test_both_settings_empty_is_no_pin() -> None:
    assert bundle_pin("", "") is None
    assert bundle_pin("  ", " ") is None


def test_the_pin_is_trimmed_and_lower_cased() -> None:
    assert bundle_pin(" AB" + "c" * 62 + " ", " 0.4 ") == BundlePin(
        card_sha256="ab" + "c" * 62, version="0.4"
    )


def test_the_settings_default_to_no_pin_and_no_url() -> None:
    settings = Settings()
    assert settings.MODEL_BUNDLE_VERSION == ""
    assert settings.MODEL_BUNDLE_SHA256 == ""
    assert settings.MODEL_BUNDLE_URL == ""


# --- verify_bundle ----------------------------------------------------------


def test_a_sealed_bundle_matches_its_pin(
    sealed: tuple[Path, BundlePin], hashed: list[str]
) -> None:
    folder, pin = sealed
    assert verify_bundle(folder, pin) is None
    # The graph is hashed last, after everything cheaper has passed.
    assert hashed == ["tokenizer.json", "model.onnx"]


def test_the_real_digests_are_compared(sealed: tuple[Path, BundlePin]) -> None:
    folder, _ = sealed
    card = _card(folder)
    graph = (folder / "model.onnx").read_bytes()
    assert card["onnx"]["sha256"] == hashlib.sha256(graph).hexdigest()
    assert pin_module.sha256_file(folder / "model.onnx") == card["onnx"]["sha256"]


def _rejection(folder: Path, pin: BundlePin) -> BundleRejection:
    rejection = verify_bundle(folder, pin)
    assert rejection is not None
    assert str(folder) not in rejection.reason
    assert folder.name not in rejection.reason
    return rejection


def test_a_card_that_is_not_the_pinned_one_is_a_mismatch(
    sealed: tuple[Path, BundlePin], hashed: list[str]
) -> None:
    folder, pin = sealed
    card = _card(folder)
    card["green_threshold"] = 0.5
    _write_card(folder, card)
    rejection = _rejection(folder, pin)
    assert rejection == BundleRejection(
        "mismatch", "model_card.json does not match MODEL_BUNDLE_SHA256"
    )
    assert hashed == []


def test_a_tampered_card_cannot_vouch_for_a_tampered_graph(
    sealed: tuple[Path, BundlePin],
) -> None:
    folder, pin = sealed
    # Swap the graph, then rewrite the card to record the new graph's digest:
    # the card's own bytes change, so the pin refuses it before the graph.
    (folder / "model.onnx").write_bytes(b"another graph")
    seal_bundle(folder)
    assert _rejection(folder, pin).reason == (
        "model_card.json does not match MODEL_BUNDLE_SHA256"
    )


def test_a_changed_graph_is_a_mismatch(sealed: tuple[Path, BundlePin]) -> None:
    folder, pin = sealed
    graph = bytearray((folder / "model.onnx").read_bytes())
    graph[-1] ^= 0xFF
    (folder / "model.onnx").write_bytes(bytes(graph))
    assert _rejection(folder, pin) == BundleRejection(
        "mismatch", "model.onnx does not match the checksum in its card"
    )


def test_a_graph_of_the_wrong_size_is_refused_without_hashing_it(
    sealed: tuple[Path, BundlePin], hashed: list[str]
) -> None:
    folder, pin = sealed
    with (folder / "model.onnx").open("ab") as handle:
        handle.write(b"\0")
    assert _rejection(folder, pin) == BundleRejection(
        "mismatch", "model.onnx is not the size its card records"
    )
    assert hashed == []


def test_a_changed_tokenizer_is_a_mismatch(sealed: tuple[Path, BundlePin]) -> None:
    folder, pin = sealed
    with (folder / "tokenizer.json").open("a", encoding="utf-8") as handle:
        handle.write(" ")
    assert _rejection(folder, pin) == BundleRejection(
        "mismatch", "tokenizer.json does not match the checksum in its card"
    )


@pytest.mark.parametrize(
    ("key", "value", "wanted"),
    [
        ("name", "keto", "keton"),
        ("version", "0.5", "0.4"),
        ("precision", "int8", "fp32"),
    ],
)
def test_the_card_must_carry_the_pinned_name_version_and_precision(
    sealed: tuple[Path, BundlePin], key: str, value: str, wanted: str
) -> None:
    folder, _ = sealed
    card = _card(folder)
    card[key] = value
    pin = BundlePin(card_sha256=_write_card(folder, card), version="0.4")
    assert _rejection(folder, pin) == BundleRejection(
        "mismatch", f"the card's {key} is {value!r}, the pin wants {wanted!r}"
    )


def test_a_bundle_of_another_version_is_refused(
    sealed: tuple[Path, BundlePin],
) -> None:
    folder, pin = sealed
    other = BundlePin(card_sha256=pin.card_sha256, version="0.5")
    assert _rejection(folder, other).kind == "mismatch"


def test_an_extra_file_is_malformed(sealed: tuple[Path, BundlePin]) -> None:
    folder, pin = sealed
    (folder / "model_int8.onnx").write_bytes(b"x")
    assert _rejection(folder, pin) == BundleRejection(
        "malformed", "the bundle holds files that are not members: ['model_int8.onnx']"
    )


def test_an_extra_folder_is_malformed(sealed: tuple[Path, BundlePin]) -> None:
    folder, pin = sealed
    (folder / "extra").mkdir()
    assert _rejection(folder, pin).kind == "malformed"


def test_a_missing_member_is_malformed(sealed: tuple[Path, BundlePin]) -> None:
    folder, pin = sealed
    (folder / "tokenizer.json").unlink()
    assert _rejection(folder, pin) == BundleRejection(
        "malformed", "the bundle lacks ['tokenizer.json']"
    )


def test_a_member_that_is_a_folder_is_malformed(
    sealed: tuple[Path, BundlePin],
) -> None:
    folder, pin = sealed
    (folder / "tokenizer.json").unlink()
    (folder / "tokenizer.json").mkdir()
    assert _rejection(folder, pin) == BundleRejection(
        "malformed", "tokenizer.json is not a plain file"
    )


def test_a_missing_folder_is_malformed(tmp_path: Path) -> None:
    pin = BundlePin(card_sha256="a" * 64, version="0.4")
    assert _rejection(tmp_path / "nowhere", pin) == BundleRejection(
        "malformed", "MODEL_BUNDLE_PATH is not a folder"
    )


def test_an_unreadable_member_is_malformed_with_no_path(
    sealed: tuple[Path, BundlePin], monkeypatch: pytest.MonkeyPatch
) -> None:
    folder, pin = sealed

    def failing(path: Path) -> str:
        raise PermissionError(13, "denied", str(path))

    monkeypatch.setattr(pin_module, "sha256_file", failing)
    assert _rejection(folder, pin) == BundleRejection(
        "malformed", "the bundle could not be read: PermissionError"
    )


@pytest.mark.parametrize(
    ("pin", "reason"),
    [
        (BundlePin("", "0.4"), "MODEL_BUNDLE_VERSION is set but MODEL_BUNDLE_SHA256"),
        (
            BundlePin("a" * 64, ""),
            "MODEL_BUNDLE_SHA256 is set but MODEL_BUNDLE_VERSION",
        ),
        (BundlePin("xyz", "0.4"), "MODEL_BUNDLE_SHA256 is not a sha256"),
    ],
)
def test_a_half_or_malformed_pin_refuses_every_card(
    pin: BundlePin, reason: str
) -> None:
    rejection = check_card(b"{}", pin)
    assert isinstance(rejection, BundleRejection)
    assert rejection.kind == "malformed"
    assert reason in rejection.reason


def _pinned(card_bytes: bytes) -> BundlePin:
    return BundlePin(hashlib.sha256(card_bytes).hexdigest(), "0.4")


def _card_bytes(**changes: Any) -> bytes:
    card: dict[str, Any] = {
        "name": "keton",
        "version": "0.4",
        "precision": "fp32",
        "onnx": {"file": "model.onnx", "sha256": "a" * 64, "bytes": 3},
        "tokenizer": {"file": "tokenizer.json", "sha256": "b" * 64},
    }
    for key, value in changes.items():
        if value is None:
            del card[key]
        else:
            card[key] = value
    return json.dumps(card).encode("utf-8")


@pytest.mark.parametrize(
    ("card_bytes", "reason"),
    [
        (b"\xff\xfe", "model_card.json is not JSON"),
        (b"{not json", "model_card.json is not JSON"),
        (b"[]", "model_card.json is not a JSON object"),
        (_card_bytes(onnx=None), "the card has no onnx entry"),
        (
            _card_bytes(onnx={"file": "../model.onnx", "sha256": "a" * 64}),
            "the card's onnx.file is '../model.onnx', not 'model.onnx'",
        ),
        (
            _card_bytes(tokenizer={"file": "tokenizer.json", "sha256": "B" * 64}),
            "the card's tokenizer.sha256 is not a sha256",
        ),
        (
            _card_bytes(onnx={"file": "model.onnx", "sha256": "a" * 64, "bytes": "3"}),
            "the card's onnx.bytes is not a size",
        ),
    ],
)
def test_a_pinned_card_that_is_not_a_bundle_card_is_malformed(
    card_bytes: bytes, reason: str
) -> None:
    rejection = check_card(card_bytes, _pinned(card_bytes))
    assert isinstance(rejection, BundleRejection)
    assert rejection.kind == "malformed"
    assert reason in rejection.reason


def test_a_card_with_no_size_is_checked_by_its_digests_alone() -> None:
    data = _card_bytes(onnx={"file": "model.onnx", "sha256": "a" * 64})
    card = check_card(data, _pinned(data))
    assert not isinstance(card, BundleRejection)
    assert card.onnx_bytes is None
    assert (card.onnx_sha256, card.tokenizer_sha256) == ("a" * 64, "b" * 64)


# --- the loader -------------------------------------------------------------


def test_the_loader_verifies_before_it_opens_anything(
    sealed: tuple[Path, BundlePin], monkeypatch: pytest.MonkeyPatch
) -> None:
    folder, pin = sealed
    (folder / "model.onnx").write_bytes(b"x" * (folder / "model.onnx").stat().st_size)

    import onnxruntime

    def never(*_: object, **__: object) -> None:
        raise AssertionError("the graph was opened before the pin was checked")

    monkeypatch.setattr(onnxruntime, "InferenceSession", never)
    with pytest.raises(BundleError, match="does not match its pin: model.onnx"):
        load_bundle(folder, batch_size=8, threads=1, pin=pin)


def test_a_bundle_that_matches_its_pin_loads(sealed: tuple[Path, BundlePin]) -> None:
    folder, pin = sealed
    state = open_bundle(folder, batch_size=8, threads=1, pin=pin)
    assert isinstance(state, ModelReady)
    assert state.runtime.version == "0.4"


def test_a_pinned_refusal_names_no_path(sealed: tuple[Path, BundlePin]) -> None:
    folder, pin = sealed
    (folder / "notes.txt").write_text("x", encoding="utf-8")
    state = open_bundle(folder, batch_size=8, threads=1, pin=pin)
    assert isinstance(state, ModelNotConfigured)
    assert state.reason == (
        "the bundle does not match its pin: "
        "the bundle holds files that are not members: ['notes.txt']"
    )
    assert str(folder.parent) not in state.reason


def test_with_no_pin_an_extra_file_still_loads_as_before(
    sealed: tuple[Path, BundlePin], hashed: list[str]
) -> None:
    folder, _ = sealed
    (folder / "notes.txt").write_text("x", encoding="utf-8")
    assert isinstance(open_bundle(folder, batch_size=8, threads=1), ModelReady)
    assert hashed == []


# --- startup ----------------------------------------------------------------


def _app_settings(folder: Path, **overrides: Any) -> Settings:
    fields: dict[str, Any] = {
        "DATABASE_URL": "sqlite:///:memory:",
        "CLASSIFIER_ENGINE": "keton",
        "MODEL_BUNDLE_PATH": str(folder),
    }
    fields.update(overrides)
    return settings_with(**fields)


def test_a_pinned_bundle_is_verified_off_the_event_loop_then_loaded(
    sealed: tuple[Path, BundlePin], monkeypatch: pytest.MonkeyPatch
) -> None:
    folder, pin = sealed
    on_loop: list[bool] = []
    real = pin_module.sha256_file

    def recording(path: Path) -> str:
        try:
            asyncio.get_running_loop()
            on_loop.append(True)
        except RuntimeError:
            on_loop.append(False)
        return real(path)

    monkeypatch.setattr(pin_module, "sha256_file", recording)
    settings = _app_settings(
        folder, MODEL_BUNDLE_SHA256=pin.card_sha256, MODEL_BUNDLE_VERSION="0.4"
    )
    with TestClient(create_app(settings=settings)) as test_client:
        health = test_client.get("/v1/health?wait_for_model=true").json()
        assert isinstance(test_client.app.state.keton, ModelReady)  # type: ignore[attr-defined]
    assert on_loop == [False, False]
    assert health["model_configured"] is True
    assert health["model_version"] == "0.4"


def test_a_bundle_that_fails_its_pin_starts_the_server_with_one_line(
    sealed: tuple[Path, BundlePin], caplog: pytest.LogCaptureFixture
) -> None:
    folder, pin = sealed
    (folder / "tokenizer.json").write_text("{}", encoding="utf-8")
    settings = _app_settings(
        folder, MODEL_BUNDLE_SHA256=pin.card_sha256, MODEL_BUNDLE_VERSION="0.4"
    )
    with caplog.at_level(logging.WARNING, logger="ketoclub.model"):
        with TestClient(create_app(settings=settings)) as test_client:
            health = test_client.get("/v1/health?wait_for_model=true").json()
            assert test_client.app.state.keton.status == "notConfigured"  # type: ignore[attr-defined]
    assert health["model_configured"] is False
    lines = [r.getMessage() for r in caplog.records if r.name == "ketoclub.model"]
    assert lines == [
        "keton bundle not loaded: the bundle does not match its pin: "
        "tokenizer.json does not match the checksum in its card"
    ]
    assert str(folder.parent) not in lines[0]


def test_a_half_pin_is_refused_at_startup(
    sealed: tuple[Path, BundlePin], caplog: pytest.LogCaptureFixture
) -> None:
    folder, _ = sealed
    settings = _app_settings(folder, MODEL_BUNDLE_VERSION="0.4")
    with caplog.at_level(logging.WARNING, logger="ketoclub.model"):
        with TestClient(create_app(settings=settings)) as test_client:
            test_client.get("/v1/health?wait_for_model=true")
            assert test_client.app.state.keton.status == "notConfigured"  # type: ignore[attr-defined]
    assert any(
        "MODEL_BUNDLE_VERSION is set but MODEL_BUNDLE_SHA256 is not" in r.getMessage()
        for r in caplog.records
    )


def test_with_no_pin_nothing_is_hashed_at_startup(
    sealed: tuple[Path, BundlePin], hashed: list[str]
) -> None:
    folder, _ = sealed
    with TestClient(create_app(settings=_app_settings(folder))) as test_client:
        test_client.get("/v1/health?wait_for_model=true")
        assert isinstance(test_client.app.state.keton, ModelReady)  # type: ignore[attr-defined]
    assert hashed == []


def test_the_kill_switch_hashes_nothing_even_with_a_pin(
    sealed: tuple[Path, BundlePin], hashed: list[str]
) -> None:
    folder, pin = sealed
    settings = _app_settings(
        folder,
        CLASSIFIER_ENGINE="off",
        MODEL_BUNDLE_SHA256=pin.card_sha256,
        MODEL_BUNDLE_VERSION="0.4",
    )
    with TestClient(create_app(settings=settings)) as test_client:
        assert test_client.app.state.keton is KETON_OFF  # type: ignore[attr-defined]
    assert hashed == []


@pytest.fixture
def google() -> Iterator[respx.Route]:
    """Gemini's old host: no test may reach it (#557)."""
    with respx.mock(assert_all_called=False) as router:
        yield router.route(host=GOOGLE_HOST).respond(500)


def test_keton_with_a_bundle_that_fails_its_pin_answers_with_rules(
    sealed: tuple[Path, BundlePin], google: respx.Route
) -> None:
    folder, pin = sealed
    card = _card(folder)
    card["version"] = "0.3"
    _write_card(folder, card)
    settings = keton_settings(
        folder, MODEL_BUNDLE_SHA256=pin.card_sha256, MODEL_BUNDLE_VERSION="0.4"
    )
    body = {
        "menu": steak_and_salad_menu(),
        "options": {"netCarbLimitGrams": 6, "dietaryConstraints": []},
    }
    with client(settings) as test_client:
        response = test_client.post("/v1/classify", json=body, headers=HEADERS)
    assert response.json()["analysis"]["engine"] == {
        "kind": "rules",
        "reason": "notConfigured",
    }
    assert not google.called
