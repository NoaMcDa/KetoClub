"""Tests for ``app.services.model_bundle`` and ``tools/fetch_model_bundle.py``
(#520): fetching the pinned bundle, respx-mocked.

The source is a made-up https address on ``example.invalid`` and the token
a made-up string: the bundle is published to a private Hugging Face
repository, but no real address or token appears here. The bundle is the
few-kilobyte stand-in of ``tests/keton_bundle.py``, sealed so its card
records its members' real checksums.
"""

import hashlib
import io
import json
import logging
from collections.abc import Iterator
from pathlib import Path
from typing import Any

import httpx
import pytest
import respx

from app.config import Settings
from app.services import model_bundle as service
from app.services.model_bundle import (
    BundleChecksumMismatch,
    BundleDownloadFailed,
    BundleMalformed,
    BundleNotConfigured,
    BundleReady,
    BundleResult,
    ensure_bundle,
)
from tests.constants import settings_with
from tests.keton_bundle import build_bundle, seal_bundle
from tools.fetch_model_bundle import EXIT_CODES, describe, main

SOURCE = "https://bundles.example.invalid/keton-0.4"
"""A stand-in source address; ``.invalid`` never resolves."""

MEMBERS = ("model_card.json", "tokenizer.json", "model.onnx")


@pytest.fixture(scope="module")
def published(tmp_path_factory: pytest.TempPathFactory) -> tuple[dict[str, bytes], str]:
    """The sealed stand-in bundle's bytes by member, and its card's sha256."""
    folder = build_bundle(tmp_path_factory.mktemp("published") / "keton-0.4")
    digest = seal_bundle(folder)
    return {name: (folder / name).read_bytes() for name in MEMBERS}, digest


@pytest.fixture
def host() -> Iterator[respx.MockRouter]:
    """The bundle's host; any request not routed here is refused."""
    with respx.mock(assert_all_called=False) as router:
        yield router


def _serve(
    host: respx.MockRouter,
    files: dict[str, bytes],
    **replacements: httpx.Response | Exception,
) -> dict[str, respx.Route]:
    routes: dict[str, respx.Route] = {}
    for name in MEMBERS:
        route = host.get(f"{SOURCE}/{name}")
        reply = replacements.get(name.replace(".", "_"))
        if isinstance(reply, Exception):
            route.mock(side_effect=reply)
        else:
            route.mock(return_value=reply or httpx.Response(200, content=files[name]))
        routes[name] = route
    return routes


def _settings(target: Path, digest: str, **overrides: Any) -> Settings:
    fields: dict[str, Any] = {
        "DATABASE_URL": "sqlite:///:memory:",
        "MODEL_BUNDLE_PATH": str(target),
        "MODEL_BUNDLE_VERSION": "0.4",
        "MODEL_BUNDLE_SHA256": digest,
        "MODEL_BUNDLE_URL": SOURCE,
    }
    fields.update(overrides)
    return settings_with(**fields)


async def _ensure(settings: Settings) -> BundleResult:
    async with httpx.AsyncClient() as client:
        return await ensure_bundle(settings, client)


def _left_beside(target: Path) -> list[str]:
    """Everything in the target's parent folder: no temporary folder may be
    left behind."""
    return sorted(p.name for p in target.parent.iterdir())


def _no_path_or_url(result: BundleResult, target: Path) -> None:
    reason = getattr(result, "reason", "")
    assert str(target.parent) not in reason
    assert "example.invalid" not in reason


# --- the settings -----------------------------------------------------------


async def test_no_settings_is_not_configured_and_sends_nothing(
    host: respx.MockRouter,
) -> None:
    result = await _ensure(Settings(DATABASE_URL="sqlite:///:memory:"))
    assert result == BundleNotConfigured("no bundle is configured")
    assert not host.calls


async def test_a_url_with_no_checksum_is_refused_before_any_request(
    tmp_path: Path, host: respx.MockRouter
) -> None:
    settings = _settings(tmp_path / "b", "", MODEL_BUNDLE_VERSION="")
    result = await _ensure(settings)
    assert result == BundleNotConfigured(
        "MODEL_BUNDLE_SHA256 and MODEL_BUNDLE_VERSION are not set"
    )
    assert not host.calls


async def test_a_half_pin_is_refused_before_any_request(
    tmp_path: Path, host: respx.MockRouter
) -> None:
    result = await _ensure(_settings(tmp_path / "b", "", MODEL_BUNDLE_VERSION="0.4"))
    assert isinstance(result, BundleNotConfigured)
    assert "MODEL_BUNDLE_SHA256 is not" in result.reason
    assert not host.calls


async def test_an_http_url_is_refused_before_any_request(
    tmp_path: Path,
    host: respx.MockRouter,
    published: tuple[dict[str, bytes], str],
) -> None:
    _, digest = published
    settings = _settings(
        tmp_path / "b", digest, MODEL_BUNDLE_URL="http://bundles.example.invalid/k"
    )
    result = await _ensure(settings)
    assert result == BundleNotConfigured("MODEL_BUNDLE_URL must be an https address")
    assert not host.calls


async def test_no_path_is_not_configured(
    host: respx.MockRouter, published: tuple[dict[str, bytes], str]
) -> None:
    _, digest = published
    result = await _ensure(_settings(Path(), digest, MODEL_BUNDLE_PATH=""))
    assert result == BundleNotConfigured("MODEL_BUNDLE_PATH is not set")
    assert not host.calls


async def test_no_bundle_and_no_url_is_not_configured(
    tmp_path: Path, host: respx.MockRouter, published: tuple[dict[str, bytes], str]
) -> None:
    _, digest = published
    result = await _ensure(_settings(tmp_path / "b", digest, MODEL_BUNDLE_URL=""))
    assert isinstance(result, BundleNotConfigured)
    assert not host.calls


# --- downloading ------------------------------------------------------------


async def test_a_matching_bundle_is_downloaded_into_place(
    tmp_path: Path, host: respx.MockRouter, published: tuple[dict[str, bytes], str]
) -> None:
    files, digest = published
    routes = _serve(host, files)
    target = tmp_path / "bundle" / "keton-0.4"
    result = await _ensure(_settings(target, digest))
    assert result == BundleReady(downloaded=True)
    assert result.status == "ready"
    assert {name: (target / name).read_bytes() for name in MEMBERS} == files
    assert _left_beside(target) == ["keton-0.4"]
    assert all(route.call_count == 1 for route in routes.values())


async def test_a_trailing_slash_on_the_url_is_one_address(
    tmp_path: Path, host: respx.MockRouter, published: tuple[dict[str, bytes], str]
) -> None:
    files, digest = published
    _serve(host, files)
    target = tmp_path / "keton-0.4"
    result = await _ensure(_settings(target, digest, MODEL_BUNDLE_URL=SOURCE + "/"))
    assert result == BundleReady(downloaded=True)


async def test_a_valid_bundle_already_present_sends_nothing(
    tmp_path: Path, host: respx.MockRouter, published: tuple[dict[str, bytes], str]
) -> None:
    files, digest = published
    target = tmp_path / "keton-0.4"
    target.mkdir()
    for name, data in files.items():
        (target / name).write_bytes(data)
    result = await _ensure(_settings(target, digest))
    assert result == BundleReady(downloaded=False)
    assert not host.calls


async def test_a_card_that_does_not_match_the_pin_stops_before_the_graph(
    tmp_path: Path, host: respx.MockRouter, published: tuple[dict[str, bytes], str]
) -> None:
    files, _ = published
    routes = _serve(host, files)
    target = tmp_path / "keton-0.4"
    result = await _ensure(_settings(target, "0" * 64))
    assert result == BundleChecksumMismatch(
        "model_card.json does not match MODEL_BUNDLE_SHA256"
    )
    assert routes["model.onnx"].call_count == 0
    assert _left_beside(target) == []
    _no_path_or_url(result, target)


async def test_a_graph_that_does_not_match_leaves_nothing_on_disk(
    tmp_path: Path, host: respx.MockRouter, published: tuple[dict[str, bytes], str]
) -> None:
    files, digest = published
    graph = bytearray(files["model.onnx"])
    graph[0] ^= 0xFF
    _serve(host, files, model_onnx=httpx.Response(200, content=bytes(graph)))
    target = tmp_path / "keton-0.4"
    result = await _ensure(_settings(target, digest))
    assert result == BundleChecksumMismatch(
        "model.onnx does not match the checksum in its card"
    )
    assert result.status == "checksumMismatch"
    assert _left_beside(target) == []


async def test_a_graph_larger_than_its_card_says_is_cut_short(
    tmp_path: Path, host: respx.MockRouter, published: tuple[dict[str, bytes], str]
) -> None:
    files, digest = published
    bigger = files["model.onnx"] + b"\0" * 10
    _serve(host, files, model_onnx=httpx.Response(200, content=bigger))
    target = tmp_path / "keton-0.4"
    result = await _ensure(_settings(target, digest))
    assert result == BundleChecksumMismatch(
        "model.onnx is larger than its card records"
    )
    assert _left_beside(target) == []


async def test_a_tokenizer_that_does_not_match_is_a_mismatch(
    tmp_path: Path, host: respx.MockRouter, published: tuple[dict[str, bytes], str]
) -> None:
    files, digest = published
    _serve(host, files, tokenizer_json=httpx.Response(200, content=b"{}"))
    target = tmp_path / "keton-0.4"
    result = await _ensure(_settings(target, digest))
    assert result == BundleChecksumMismatch(
        "tokenizer.json does not match the checksum in its card"
    )


async def test_a_mismatch_leaves_an_existing_good_bundle_untouched(
    tmp_path: Path, host: respx.MockRouter, published: tuple[dict[str, bytes], str]
) -> None:
    # A good keton-0.4 is in place; the settings now pin a bundle whose card
    # is not what the host serves. The download is refused and the old
    # bundle stays exactly as it was.
    files, _ = published
    target = tmp_path / "keton"
    target.mkdir()
    for name, data in files.items():
        (target / name).write_bytes(data)
    _serve(host, files)
    result = await _ensure(_settings(target, "1" * 64))
    assert isinstance(result, BundleChecksumMismatch)
    assert {name: (target / name).read_bytes() for name in MEMBERS} == files
    assert _left_beside(target) == ["keton"]


async def test_a_broken_bundle_in_place_is_replaced(
    tmp_path: Path, host: respx.MockRouter, published: tuple[dict[str, bytes], str]
) -> None:
    files, digest = published
    target = tmp_path / "keton-0.4"
    target.mkdir()
    (target / "model.onnx").write_bytes(b"half a download")
    _serve(host, files)
    result = await _ensure(_settings(target, digest))
    assert result == BundleReady(downloaded=True)
    assert {name: (target / name).read_bytes() for name in MEMBERS} == files
    assert _left_beside(target) == ["keton-0.4"]


async def test_a_folder_holding_other_files_is_never_replaced(
    tmp_path: Path, host: respx.MockRouter, published: tuple[dict[str, bytes], str]
) -> None:
    files, digest = published
    target = tmp_path / "keton-0.4"
    target.mkdir()
    (target / "notes.txt").write_text("mine", encoding="utf-8")
    _serve(host, files)
    result = await _ensure(_settings(target, digest))
    assert isinstance(result, BundleMalformed)
    assert result.status == "malformedBundle"
    assert (target / "notes.txt").read_text(encoding="utf-8") == "mine"
    assert not host.calls


async def test_a_failed_swap_puts_the_old_folder_back(
    tmp_path: Path,
    host: respx.MockRouter,
    published: tuple[dict[str, bytes], str],
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    files, digest = published
    target = tmp_path / "keton-0.4"
    target.mkdir()
    (target / "model.onnx").write_bytes(b"old")
    _serve(host, files)
    real_rename = Path.rename

    def rename(self: Path, destination: Path) -> Path:
        if self.name.startswith(".keton-download-"):
            raise PermissionError(13, "busy")
        return real_rename(self, destination)

    monkeypatch.setattr(Path, "rename", rename)
    result = await _ensure(_settings(target, digest))
    assert result == BundleDownloadFailed("could not write the bundle: PermissionError")
    assert (target / "model.onnx").read_bytes() == b"old"
    assert _left_beside(target) == ["keton-0.4"]


# --- a malformed bundle -----------------------------------------------------


def _card_with(files: dict[str, bytes], **changes: Any) -> bytes:
    card = json.loads(files["model_card.json"])
    for key, value in changes.items():
        card[key] = value
    return json.dumps(card).encode("utf-8")


async def _serve_card(
    tmp_path: Path, host: respx.MockRouter, files: dict[str, bytes], card: bytes
) -> tuple[BundleResult, Path]:
    _serve(host, files, model_card_json=httpx.Response(200, content=card))
    target = tmp_path / "keton-0.4"
    result = await _ensure(_settings(target, hashlib.sha256(card).hexdigest()))
    return result, target


async def test_a_card_missing_a_member_is_malformed(
    tmp_path: Path, host: respx.MockRouter, published: tuple[dict[str, bytes], str]
) -> None:
    files, _ = published
    card = _card_with(files, tokenizer={"file": "tokenizer.json"})
    result, target = await _serve_card(tmp_path, host, files, card)
    assert result == BundleMalformed(
        "the card's tokenizer.sha256 is not a sha256 (64 hex digits)"
    )
    assert _left_beside(target) == []


async def test_a_card_naming_an_unexpected_member_is_malformed(
    tmp_path: Path, host: respx.MockRouter, published: tuple[dict[str, bytes], str]
) -> None:
    files, _ = published
    card = _card_with(files, onnx={"file": "model_int8.onnx", "sha256": "a" * 64})
    result, _ = await _serve_card(tmp_path, host, files, card)
    assert result == BundleMalformed(
        "the card's onnx.file is 'model_int8.onnx', not 'model.onnx'"
    )


async def test_a_card_naming_a_path_outside_the_folder_is_malformed(
    tmp_path: Path, host: respx.MockRouter, published: tuple[dict[str, bytes], str]
) -> None:
    files, _ = published
    card = _card_with(files, onnx={"file": "../../model.onnx", "sha256": "a" * 64})
    result, target = await _serve_card(tmp_path, host, files, card)
    assert isinstance(result, BundleMalformed)
    assert "'../../model.onnx'" in result.reason
    assert _left_beside(target) == []
    assert not (tmp_path.parent / "model.onnx").exists()


async def test_a_card_of_another_version_is_a_mismatch(
    tmp_path: Path, host: respx.MockRouter, published: tuple[dict[str, bytes], str]
) -> None:
    files, _ = published
    card = _card_with(files, version="0.5")
    result, _ = await _serve_card(tmp_path, host, files, card)
    assert result == BundleChecksumMismatch(
        "the card's version is '0.5', the pin wants '0.4'"
    )


async def test_a_huge_card_is_malformed(
    tmp_path: Path, host: respx.MockRouter, published: tuple[dict[str, bytes], str]
) -> None:
    files, _ = published
    card = b" " * (service.CARD_LIMIT_BYTES + 1)
    result, _ = await _serve_card(tmp_path, host, files, card)
    assert result == BundleMalformed("model_card.json is too large")


async def test_a_local_bundle_with_an_extra_member_and_no_url_is_malformed(
    tmp_path: Path, host: respx.MockRouter, published: tuple[dict[str, bytes], str]
) -> None:
    files, digest = published
    target = tmp_path / "keton-0.4"
    target.mkdir()
    for name, data in files.items():
        (target / name).write_bytes(data)
    (target / "extra.bin").write_bytes(b"x")
    result = await _ensure(_settings(target, digest, MODEL_BUNDLE_URL=""))
    assert isinstance(result, BundleMalformed)
    assert "['extra.bin']" in result.reason
    assert not host.calls


async def test_a_local_bundle_of_the_wrong_card_and_no_url_is_a_mismatch(
    tmp_path: Path, host: respx.MockRouter, published: tuple[dict[str, bytes], str]
) -> None:
    files, _ = published
    target = tmp_path / "keton-0.4"
    target.mkdir()
    for name, data in files.items():
        (target / name).write_bytes(data)
    result = await _ensure(_settings(target, "2" * 64, MODEL_BUNDLE_URL=""))
    assert isinstance(result, BundleChecksumMismatch)


# --- failed requests --------------------------------------------------------


@pytest.mark.parametrize("member", MEMBERS)
async def test_a_non_2xx_reply_is_a_failed_download(
    tmp_path: Path,
    host: respx.MockRouter,
    published: tuple[dict[str, bytes], str],
    member: str,
) -> None:
    files, digest = published
    _serve(host, files, **{member.replace(".", "_"): httpx.Response(500)})
    target = tmp_path / "keton-0.4"
    result = await _ensure(_settings(target, digest))
    assert result == BundleDownloadFailed(f"{member}: the host answered 500")
    assert result.status == "downloadFailed"
    assert _left_beside(target) == []
    _no_path_or_url(result, target)


@pytest.mark.parametrize("member", MEMBERS)
async def test_a_timeout_is_a_failed_download(
    tmp_path: Path,
    host: respx.MockRouter,
    published: tuple[dict[str, bytes], str],
    member: str,
) -> None:
    files, digest = published
    _serve(host, files, **{member.replace(".", "_"): httpx.ReadTimeout("slow")})
    target = tmp_path / "keton-0.4"
    result = await _ensure(_settings(target, digest))
    assert result == BundleDownloadFailed(f"{member}: the request timed out")
    assert _left_beside(target) == []


async def test_no_answer_is_a_failed_download(
    tmp_path: Path, host: respx.MockRouter, published: tuple[dict[str, bytes], str]
) -> None:
    files, digest = published
    _serve(host, files, model_card_json=httpx.ConnectError("refused"))
    result = await _ensure(_settings(tmp_path / "keton-0.4", digest))
    assert result == BundleDownloadFailed("model_card.json: ConnectError")


async def test_a_redirect_is_followed(
    tmp_path: Path, host: respx.MockRouter, published: tuple[dict[str, bytes], str]
) -> None:
    files, digest = published
    mirror = "https://mirror.example.invalid/m.onnx"
    _serve(
        host,
        files,
        model_onnx=httpx.Response(302, headers={"Location": mirror}),
    )
    host.get(mirror).respond(200, content=files["model.onnx"])
    result = await _ensure(_settings(tmp_path / "keton-0.4", digest))
    assert result == BundleReady(downloaded=True)


async def test_a_redirect_away_from_https_is_refused(
    tmp_path: Path, host: respx.MockRouter, published: tuple[dict[str, bytes], str]
) -> None:
    files, digest = published
    mirror = "http://mirror.example.invalid/m.onnx"
    _serve(
        host,
        files,
        model_onnx=httpx.Response(302, headers={"Location": mirror}),
    )
    host.get(mirror).respond(200, content=files["model.onnx"])
    target = tmp_path / "keton-0.4"
    result = await _ensure(_settings(target, digest))
    assert result == BundleDownloadFailed("model.onnx: redirected away from https")
    assert _left_beside(target) == []


async def test_no_temporary_folder_is_a_failed_download(
    tmp_path: Path,
    host: respx.MockRouter,
    published: tuple[dict[str, bytes], str],
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    _, digest = published

    def failing(**_: object) -> str:
        raise PermissionError(13, "denied")

    monkeypatch.setattr(service.tempfile, "mkdtemp", failing)
    result = await _ensure(_settings(tmp_path / "keton-0.4", digest))
    assert result == BundleDownloadFailed(
        "no temporary folder beside MODEL_BUNDLE_PATH: PermissionError"
    )
    assert not host.calls


async def test_an_unexpected_error_never_escapes(
    tmp_path: Path,
    host: respx.MockRouter,
    published: tuple[dict[str, bytes], str],
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    files, digest = published
    _serve(host, files)

    def broken(*_: object) -> None:
        raise ValueError("bug")

    monkeypatch.setattr(service, "_move_into_place", broken)
    target = tmp_path / "keton-0.4"
    result = await _ensure(_settings(target, digest))
    assert result == BundleDownloadFailed("unexpected ValueError")
    assert _left_beside(target) == []


# --- the command-line tool --------------------------------------------------


def test_the_tool_exits_0_only_when_ready(
    tmp_path: Path, host: respx.MockRouter, published: tuple[dict[str, bytes], str]
) -> None:
    files, digest = published
    _serve(host, files)
    target = tmp_path / "keton-0.4"
    out = io.StringIO()
    assert main(_settings(target, digest), stdout=out) == 0
    assert out.getvalue() == "ready: the pinned bundle is downloaded and verified\n"
    out = io.StringIO()
    assert main(_settings(target, digest), stdout=out) == 0
    assert out.getvalue() == "ready: the pinned bundle is already in place\n"


def test_the_tool_exits_1_on_anything_else(tmp_path: Path) -> None:
    out = io.StringIO()
    assert main(Settings(DATABASE_URL="sqlite:///:memory:"), stdout=out) == 1
    assert out.getvalue() == "notConfigured: no bundle is configured\n"


@pytest.mark.parametrize(
    ("result", "line"),
    [
        (BundleDownloadFailed("model.onnx: x"), "downloadFailed: model.onnx: x"),
        (BundleChecksumMismatch("y"), "checksumMismatch: y"),
        (BundleMalformed("z"), "malformedBundle: z"),
    ],
)
def test_the_tool_prints_the_status_and_reason(result: BundleResult, line: str) -> None:
    assert describe(result) == line


# --- the digests a failed image build names (#540) --------------------------


async def test_a_card_mismatch_carries_the_pinned_and_the_actual_digest(
    tmp_path: Path, host: respx.MockRouter, published: tuple[dict[str, bytes], str]
) -> None:
    files, digest = published
    _serve(host, files)
    result = await _ensure(_settings(tmp_path / "keton-0.4", "0" * 64))
    assert isinstance(result, BundleChecksumMismatch)
    assert (result.expected, result.actual) == ("0" * 64, digest)
    assert describe(result) == (
        "checksumMismatch: model_card.json does not match MODEL_BUNDLE_SHA256 "
        f"(expected sha256 {'0' * 64}, actual {digest})"
    )


async def test_a_cut_graph_names_both_digests(
    tmp_path: Path, host: respx.MockRouter, published: tuple[dict[str, bytes], str]
) -> None:
    files, digest = published
    cut = files["model.onnx"][: len(files["model.onnx"]) // 2]
    _serve(host, files, model_onnx=httpx.Response(200, content=cut))
    result = await _ensure(_settings(tmp_path / "keton-0.4", digest))
    assert isinstance(result, BundleChecksumMismatch)
    assert result.expected == hashlib.sha256(files["model.onnx"]).hexdigest()
    assert result.actual == hashlib.sha256(cut).hexdigest()
    assert f"actual {result.actual})" in describe(result)


async def test_a_graph_cut_short_as_too_large_names_the_expected_digest(
    tmp_path: Path, host: respx.MockRouter, published: tuple[dict[str, bytes], str]
) -> None:
    files, digest = published
    bigger = files["model.onnx"] + b"\0" * 10
    _serve(host, files, model_onnx=httpx.Response(200, content=bigger))
    result = await _ensure(_settings(tmp_path / "keton-0.4", digest))
    assert isinstance(result, BundleChecksumMismatch)
    assert describe(result).endswith(
        f"(expected sha256 {hashlib.sha256(files['model.onnx']).hexdigest()}, "
        "actual not hashed, the download was cut short)"
    )


def test_a_mismatch_of_a_field_names_no_digest() -> None:
    result = BundleChecksumMismatch("the card's version is '0.3', the pin wants '0.4'")
    assert "sha256" not in describe(result)


# --- a private repository: the token ---------------------------------------

TOKEN = "hf_madeUpTestToken0123456789abcdef"
"""A stand-in token; it must never appear in a log, a reason or a repr."""

MIRROR = "https://storage.example.invalid/blobs/onnx?signed=1"
"""A stand-in storage host that ``/resolve/`` redirects a large file to."""


def _authorization(call: Any) -> str | None:
    value = call.request.headers.get("Authorization")
    return None if value is None else str(value)


async def test_no_token_sends_no_authorization_header(
    tmp_path: Path, host: respx.MockRouter, published: tuple[dict[str, bytes], str]
) -> None:
    files, digest = published
    _serve(host, files)
    result = await _ensure(_settings(tmp_path / "keton-0.4", digest))
    assert result == BundleReady(downloaded=True)
    assert len(host.calls) == 3
    assert all(_authorization(call) is None for call in host.calls)


async def test_a_token_is_sent_as_a_bearer_header_to_the_bundle_host(
    tmp_path: Path, host: respx.MockRouter, published: tuple[dict[str, bytes], str]
) -> None:
    files, digest = published
    _serve(host, files)
    settings = _settings(
        tmp_path / "keton-0.4", digest, MODEL_BUNDLE_TOKEN=f"  {TOKEN}\n"
    )
    result = await _ensure(settings)
    assert result == BundleReady(downloaded=True)
    assert [_authorization(call) for call in host.calls] == [f"Bearer {TOKEN}"] * 3


async def test_a_cross_host_redirect_drops_the_token_and_still_succeeds(
    tmp_path: Path, host: respx.MockRouter, published: tuple[dict[str, bytes], str]
) -> None:
    files, digest = published
    routes = _serve(
        host, files, model_onnx=httpx.Response(302, headers={"Location": MIRROR})
    )
    mirror = host.get(MIRROR).respond(200, content=files["model.onnx"])
    settings = _settings(tmp_path / "keton-0.4", digest, MODEL_BUNDLE_TOKEN=TOKEN)
    result = await _ensure(settings)
    assert result == BundleReady(downloaded=True)
    assert _authorization(routes["model.onnx"].calls.last) == f"Bearer {TOKEN}"
    assert mirror.call_count == 1
    assert _authorization(mirror.calls.last) is None
    assert TOKEN not in str(mirror.calls.last.request.headers)


async def test_another_port_on_the_same_host_is_another_host(
    tmp_path: Path, host: respx.MockRouter, published: tuple[dict[str, bytes], str]
) -> None:
    files, digest = published
    elsewhere = "https://bundles.example.invalid:8443/m.onnx"
    _serve(host, files, model_onnx=httpx.Response(307, headers={"Location": elsewhere}))
    mirror = host.get(elsewhere).respond(200, content=files["model.onnx"])
    settings = _settings(tmp_path / "keton-0.4", digest, MODEL_BUNDLE_TOKEN=TOKEN)
    assert await _ensure(settings) == BundleReady(downloaded=True)
    assert _authorization(mirror.calls.last) is None


async def test_a_redirect_on_the_same_host_keeps_the_token(
    tmp_path: Path, host: respx.MockRouter, published: tuple[dict[str, bytes], str]
) -> None:
    files, digest = published
    moved = "https://bundles.example.invalid/renamed/model.onnx"
    _serve(
        host,
        files,
        model_onnx=httpx.Response(307, headers={"Location": "/renamed/model.onnx"}),
    )
    route = host.get(moved).respond(200, content=files["model.onnx"])
    settings = _settings(tmp_path / "keton-0.4", digest, MODEL_BUNDLE_TOKEN=TOKEN)
    assert await _ensure(settings) == BundleReady(downloaded=True)
    assert _authorization(route.calls.last) == f"Bearer {TOKEN}"


async def test_a_client_with_its_own_auth_sends_nothing_to_another_host(
    tmp_path: Path, host: respx.MockRouter, published: tuple[dict[str, bytes], str]
) -> None:
    files, digest = published
    _serve(host, files, model_onnx=httpx.Response(302, headers={"Location": MIRROR}))
    mirror = host.get(MIRROR).respond(200, content=files["model.onnx"])
    settings = _settings(tmp_path / "keton-0.4", digest, MODEL_BUNDLE_TOKEN=TOKEN)
    async with httpx.AsyncClient(
        auth=("user", "pass"), headers={"Authorization": "Bearer default"}
    ) as client:
        result = await ensure_bundle(settings, client)
    assert result == BundleReady(downloaded=True)
    assert _authorization(mirror.calls.last) is None


async def test_too_many_redirects_is_a_failed_download(
    tmp_path: Path, host: respx.MockRouter, published: tuple[dict[str, bytes], str]
) -> None:
    files, digest = published
    _serve(
        host,
        files,
        model_card_json=httpx.Response(
            302, headers={"Location": f"{SOURCE}/model_card.json"}
        ),
    )
    result = await _ensure(_settings(tmp_path / "keton-0.4", digest))
    assert result == BundleDownloadFailed("model_card.json: too many redirects")
    assert len(host.calls) == service.MAX_REDIRECTS + 1


async def test_a_token_a_header_cannot_carry_is_refused_before_any_request(
    tmp_path: Path, host: respx.MockRouter, published: tuple[dict[str, bytes], str]
) -> None:
    _, digest = published
    bad = "hf_abc def\r\nX-Injected: 1"
    settings = _settings(tmp_path / "keton-0.4", digest, MODEL_BUNDLE_TOKEN=bad)
    result = await _ensure(settings)
    assert isinstance(result, BundleNotConfigured)
    assert "MODEL_BUNDLE_TOKEN" in result.reason
    assert "abc" not in result.reason
    assert not host.calls


async def test_a_bad_token_does_not_matter_when_the_bundle_is_in_place(
    tmp_path: Path, host: respx.MockRouter, published: tuple[dict[str, bytes], str]
) -> None:
    files, digest = published
    target = tmp_path / "keton-0.4"
    target.mkdir()
    for name, data in files.items():
        (target / name).write_bytes(data)
    settings = _settings(target, digest, MODEL_BUNDLE_TOKEN="a b")
    assert await _ensure(settings) == BundleReady(downloaded=False)
    assert not host.calls


@pytest.mark.parametrize("code", [401, 403])
async def test_a_refusal_without_a_token_says_the_token_is_not_set(
    tmp_path: Path,
    host: respx.MockRouter,
    published: tuple[dict[str, bytes], str],
    code: int,
) -> None:
    files, digest = published
    _serve(host, files, model_card_json=httpx.Response(code))
    target = tmp_path / "keton-0.4"
    result = await _ensure(_settings(target, digest))
    assert result == BundleDownloadFailed(
        f"model_card.json: the host answered {code}: the repository is "
        "private and MODEL_BUNDLE_TOKEN is not set",
        cause="accessDenied",
    )
    assert _left_beside(target) == []


async def test_a_refused_token_says_so_without_the_token(
    tmp_path: Path, host: respx.MockRouter, published: tuple[dict[str, bytes], str]
) -> None:
    files, digest = published
    _serve(host, files, tokenizer_json=httpx.Response(401))
    target = tmp_path / "keton-0.4"
    settings = _settings(target, digest, MODEL_BUNDLE_TOKEN=TOKEN)
    result = await _ensure(settings)
    assert isinstance(result, BundleDownloadFailed)
    assert result.cause == "accessDenied"
    assert result.reason == (
        "tokenizer.json: the host answered 401: MODEL_BUNDLE_TOKEN was "
        "refused: it is wrong, expired or has no read access to the repository"
    )
    assert TOKEN not in repr(result)
    assert _left_beside(target) == []


async def test_a_404_without_a_token_says_the_token_may_be_missing(
    tmp_path: Path, host: respx.MockRouter, published: tuple[dict[str, bytes], str]
) -> None:
    files, digest = published
    _serve(host, files, model_card_json=httpx.Response(404))
    result = await _ensure(_settings(tmp_path / "keton-0.4", digest))
    assert result == BundleDownloadFailed(
        "model_card.json: the host answered 404: no such repository, tag or "
        "file at MODEL_BUNDLE_URL; a private repository answers 404 to a "
        "caller with no token, so MODEL_BUNDLE_TOKEN may be missing",
        cause="notFound",
    )


async def test_a_404_with_a_token_names_the_repository_tag_or_file(
    tmp_path: Path, host: respx.MockRouter, published: tuple[dict[str, bytes], str]
) -> None:
    files, digest = published
    _serve(host, files, model_onnx=httpx.Response(404))
    settings = _settings(tmp_path / "keton-0.4", digest, MODEL_BUNDLE_TOKEN=TOKEN)
    result = await _ensure(settings)
    assert result == BundleDownloadFailed(
        "model.onnx: the host answered 404: no such repository, tag or file "
        "at MODEL_BUNDLE_URL, or MODEL_BUNDLE_TOKEN has no access to the "
        "repository",
        cause="notFound",
    )


@pytest.mark.parametrize("code", [403, 404])
async def test_a_storage_host_refusal_is_not_about_the_token(
    tmp_path: Path,
    host: respx.MockRouter,
    published: tuple[dict[str, bytes], str],
    code: int,
) -> None:
    files, digest = published
    _serve(host, files, model_onnx=httpx.Response(302, headers={"Location": MIRROR}))
    host.get(MIRROR).respond(code)
    settings = _settings(tmp_path / "keton-0.4", digest, MODEL_BUNDLE_TOKEN=TOKEN)
    result = await _ensure(settings)
    assert result == BundleDownloadFailed(
        f"model.onnx: the storage host it was redirected to answered {code}"
    )


async def test_the_token_is_in_no_log_record_reason_or_repr(
    tmp_path: Path,
    host: respx.MockRouter,
    published: tuple[dict[str, bytes], str],
    caplog: pytest.LogCaptureFixture,
) -> None:
    files, digest = published
    caplog.set_level(logging.DEBUG)
    results: list[BundleResult] = []
    for name, reply in (
        ("model_card_json", httpx.Response(401)),
        ("model_card_json", httpx.Response(404)),
        ("tokenizer_json", httpx.ReadTimeout("slow")),
        ("model_onnx", httpx.ConnectError("refused")),
        ("model_onnx", httpx.Response(302, headers={"Location": MIRROR})),
    ):
        host.reset()
        host.routes.clear()
        _serve(host, files, **{name: reply})
        host.get(MIRROR).respond(200, content=files["model.onnx"])
        target = tmp_path / f"keton-{len(results)}"
        settings = _settings(target, digest, MODEL_BUNDLE_TOKEN=TOKEN)
        results.append(await _ensure(settings))
        assert TOKEN not in repr(settings)
        assert TOKEN not in str(settings)
    assert results[-1] == BundleReady(downloaded=True)
    for result in results:
        assert TOKEN not in repr(result)
        assert TOKEN not in describe(result)
    assert caplog.records, "httpx logged nothing: the check would be empty"
    for record in caplog.records:
        assert TOKEN not in record.getMessage()
        assert TOKEN not in repr(record.args)


def test_the_tool_prints_no_token(
    tmp_path: Path,
    host: respx.MockRouter,
    published: tuple[dict[str, bytes], str],
    capsys: pytest.CaptureFixture[str],
) -> None:
    files, digest = published
    _serve(host, files, model_card_json=httpx.Response(403))
    out = io.StringIO()
    settings = _settings(tmp_path / "keton-0.4", digest, MODEL_BUNDLE_TOKEN=TOKEN)
    assert main(settings, stdout=out) == EXIT_CODES["accessDenied"]
    assert out.getvalue().startswith("accessDenied: model_card.json: ")
    captured = capsys.readouterr()
    assert TOKEN not in out.getvalue() + captured.out + captured.err


@pytest.mark.parametrize(
    ("reply", "label", "code"),
    [
        (httpx.Response(401), "accessDenied", 3),
        (httpx.Response(403), "accessDenied", 3),
        (httpx.Response(404), "notFound", 4),
        (httpx.Response(500), "downloadFailed", 2),
        (httpx.Response(200, content=b"{}"), "checksumMismatch", 5),
    ],
)
def test_each_failure_has_its_own_exit_status(
    tmp_path: Path,
    host: respx.MockRouter,
    published: tuple[dict[str, bytes], str],
    reply: httpx.Response,
    label: str,
    code: int,
) -> None:
    files, digest = published
    _serve(host, files, model_card_json=reply)
    out = io.StringIO()
    assert main(_settings(tmp_path / "keton-0.4", digest), stdout=out) == code
    assert EXIT_CODES[label] == code
    assert out.getvalue().startswith(f"{label}: ")


def test_every_exit_status_is_distinct() -> None:
    assert len(set(EXIT_CODES.values())) == len(EXIT_CODES)
    assert EXIT_CODES["ready"] == 0
