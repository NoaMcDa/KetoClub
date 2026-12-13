"""The seed's ``read`` step: each candidate's website read and classified
by the backend's own ``POST /v1/website-menu``, run in this process (D49).

Nothing is reimplemented. :class:`WebsiteReader` builds the FastAPI app
(``app.main.create_app``) with settings made for a batch run
(:func:`reader_settings`), starts its lifespan, wraps the website client in
:class:`app.seed.polite.PoliteClient` and posts each website to the route
over an in-process ASGI transport. So the menu is found exactly as a
pasted link finds it (the D19 reader: JSON-LD, the page's own text, one
menu link, a PDF read by the scan reader, D33) and classified exactly as
the route classifies it (``app.services.classify.classify``: Keton, under
source ``website``). The in-process app stores nothing (the menu store is
off): a restaurant reaches the map only through the ``approve`` step.

Keton comes from the bundle at ``MODEL_BUNDLE_PATH`` (or ``--bundle``).
Without one, or when it fails to load, every menu is reported "not
classified: model unavailable" and carries no score: the rule engine's
answer is never presented as Keton's.

:func:`read_all` reads every distinct website once (a chain's branches
share one), appends each result to ``reads.jsonl`` as it goes, and on a
second run skips the websites already read, so a long run can stop and
resume.
"""

import hashlib
import json
from collections.abc import Awaitable, Callable, Sequence
from contextlib import AbstractAsyncContextManager
from dataclasses import asdict, dataclass
from pathlib import Path
from types import TracebackType
from typing import Any, Final, Self

import httpx
from fastapi import FastAPI

from app.config import Settings
from app.keto.language import menu_language
from app.keto.models import Menu, MenuAnalysed, counts_as_analysis
from app.keto.score import VerdictCounts
from app.main import create_app
from app.model.runtime_state import ModelReady
from app.seed.candidates import Candidate
from app.seed.polite import Pacer, PoliteClient
from app.services.website_fetch import MAX_REDIRECTS

INSTALL_ID: Final = "5eed5eed5eed5eed5eed5eed5eed5eed"
"""The in-process route's install id: it keys only that app's own
(roomy) budgets and never leaves this process."""

DEFAULT_OPTIONS: Final = {"netCarbLimitGrams": 6, "dietaryConstraints": []}
"""The options every app build classifies under since D37."""

DEFAULT_CONTACT_URL: Final = "https://github.com/NoaMcDa/KetoClub"

ResolveHost = Callable[[str], Awaitable[list[str]]]

# Classification codes (the report words them).
KETON: Final = "keton"
MODEL_UNAVAILABLE: Final = "modelUnavailable"
ENGLISH_MENU: Final = "englishMenu"
OTHER_LANGUAGE: Final = "otherLanguage"
NO_DISHES: Final = "noDishes"
KETON_BUSY: Final = "ketonBusy"
KETON_TIMEOUT: Final = "ketonTimeout"
KETON_FAILED: Final = "ketonFailed"

_RULES_REASONS: Final = {
    "rateLimited": KETON_BUSY,
    "timeout": KETON_TIMEOUT,
    "badResponse": KETON_FAILED,
    "notConfigured": MODEL_UNAVAILABLE,
}


def user_agent(contact_url: str = DEFAULT_CONTACT_URL) -> str:
    """The seed's User-Agent: the ``KetoClubBot`` token robots.txt rules
    name, what it is doing and where to read about it. No e-mail."""
    return f"KetoClubBot/1.0 (+{contact_url}; map seed from restaurant websites)"


def reader_settings(
    *,
    bundle: str | None,
    delay_seconds: float,
    contact_url: str = DEFAULT_CONTACT_URL,
    **overrides: Any,
) -> Settings:
    """Settings for the in-process app.

    The environment and ``.env`` still supply what they name (the bundle's
    pin, ``TESSERACT_CMD`` for a PDF with no text layer); these override:
    an in-memory database, the menu store, the map routes, the place
    search and the prediction log off, Keton on for ``website`` with
    ``bundle`` (``None`` keeps ``MODEL_BUNDLE_PATH``), the seed's
    User-Agent, budgets too roomy to bind (the seed's own pacing binds),
    every dish to Keton in one pass with a long deadline, and a fetch
    deadline that leaves room for the pacing of every redirect hop.
    """
    fields: dict[str, Any] = {
        "DATABASE_URL": "sqlite:///:memory:",
        "MENU_STORE_ENABLED": False,
        "RESTAURANTS_ENABLED": False,
        "PLACE_SEARCH_ENABLED": False,
        "MONGODB_URI": "",
        "ADMIN_TOKEN": "",
        "ALLOWED_HOSTS": "localhost",
        "CLASSIFIER_ENGINE": "keton",
        "KETON_SOURCES": "website",
        "KETON_RATE_LIMIT_PER_MINUTE": 10**6,
        "KETON_RATE_LIMIT_PER_DAY": 10**9,
        "KETON_MAX_DISHES": 1000,
        "KETON_BACKGROUND_TAIL": False,
        "KETON_DEADLINE_SECONDS": 900,
        "WEBSITE_USER_AGENT": user_agent(contact_url),
        "WEBSITE_HOST_RATE_LIMIT_PER_MINUTE": 10**6,
        "WEBSITE_RATE_LIMIT_PER_MINUTE": 10**6,
        "WEBSITE_FETCH_DEADLINE_SECONDS": 60 + delay_seconds * (MAX_REDIRECTS + 2),
    }
    if bundle is not None:
        fields["MODEL_BUNDLE_PATH"] = bundle
    fields.update(overrides)
    return Settings(**fields)


@dataclass(frozen=True, slots=True)
class ReadResult:
    """What reading one website came to.

    ``found`` is whether a menu with dishes was read; ``reason`` says why
    not (the route's reason, such as ``disallowedByRobots`` or
    ``menuNotFound``, or the seed's own, such as ``platformWebsite``).
    ``classification`` is one of this module's codes; ``score`` and the
    counts are the food-only ones the map shows (D21), set only for a
    Keton analysis. ``menu_file`` names the saved menu and analysis in the
    work folder's ``menus/``.
    """

    website: str
    found: bool
    reason: str | None = None
    menu_from: str | None = None
    dish_count: int = 0
    classification: str | None = None
    engine: str | None = None
    score: float | None = None
    green: int | None = None
    yellow: int | None = None
    hidden_carb_yellow: int | None = None
    red: int | None = None
    menu_file: str | None = None

    def to_json(self) -> dict[str, Any]:
        return asdict(self)

    @classmethod
    def from_json(cls, raw: dict[str, Any]) -> "ReadResult":
        fields: dict[str, Any] = {
            key: raw.get(key) for key in cls.__dataclass_fields__ if key in raw
        }
        return cls(**fields)


def menu_file_name(website: str) -> str:
    """The file a website's menu is saved as: a hash of its address, so no
    address reaches a file name."""
    return hashlib.sha256(website.encode()).hexdigest()[:20] + ".json"


def judge(
    website: str,
    menu: Menu,
    analysis: MenuAnalysed | None,
    *,
    model_problem: str | None,
) -> ReadResult:
    """A route answer (a menu, and its analysis or none) as a
    :class:`ReadResult`, before the menu is saved. Pure."""
    dishes = menu.all_dishes()
    menu_from = "pdf" if any(dish.page is not None for dish in dishes) else "page"
    base = ReadResult(
        website=website,
        found=bool(dishes),
        reason=None if dishes else "noDishesFound",
        menu_from=menu_from,
        dish_count=len(dishes),
    )
    if not dishes:
        return _with(base, classification=NO_DISHES)
    if analysis is None:
        language = menu_language(menu)
        code = ENGLISH_MENU if language == "en" else OTHER_LANGUAGE
        return _with(base, classification=code)
    engine = analysis.engine
    if counts_as_analysis(engine):
        counts = VerdictCounts.of(menu, analysis)
        name = f"{getattr(engine, 'model', '')} {getattr(engine, 'version', '')}"
        return _with(
            base,
            classification=KETON,
            engine=name.strip(),
            score=counts.score,
            green=counts.green,
            yellow=counts.yellow,
            hidden_carb_yellow=counts.hidden_carb_yellow,
            red=counts.red,
        )
    code = _RULES_REASONS.get(str(getattr(engine, "reason", "")), MODEL_UNAVAILABLE)
    if model_problem:
        code = MODEL_UNAVAILABLE
    return _with(base, classification=code)


def _with(result: ReadResult, **changes: Any) -> ReadResult:
    return ReadResult(**{**result.to_json(), **changes})


class WebsiteReader(AbstractAsyncContextManager["WebsiteReader"]):
    """The in-process ``/v1/website-menu``, entered once for a whole run."""

    def __init__(
        self,
        settings: Settings,
        pacer: Pacer,
        menus_dir: Path,
        *,
        resolve_host: ResolveHost | None = None,
    ) -> None:
        self._settings = settings
        self._pacer = pacer
        self._menus_dir = menus_dir
        self._resolve_host = resolve_host
        self._app: FastAPI | None = None
        self._lifespan: AbstractAsyncContextManager[Any] | None = None
        self._client: httpx.AsyncClient | None = None

    async def __aenter__(self) -> Self:
        app = create_app(settings=self._settings)
        if self._resolve_host is not None:
            app.state.resolve_host = self._resolve_host
        lifespan = app.router.lifespan_context(app)
        await lifespan.__aenter__()
        app.state.website_http_client = PoliteClient(
            app.state.website_http_client, self._pacer
        )
        self._app, self._lifespan = app, lifespan
        self._client = httpx.AsyncClient(
            transport=httpx.ASGITransport(app=app),
            base_url="http://localhost",
            timeout=None,
        )
        return self

    async def __aexit__(
        self,
        exc_type: type[BaseException] | None,
        exc: BaseException | None,
        traceback: TracebackType | None,
    ) -> None:
        if self._client is not None:
            await self._client.aclose()
        if self._lifespan is not None:
            await self._lifespan.__aexit__(exc_type, exc, traceback)

    @property
    def model_problem(self) -> str | None:
        """Why Keton cannot answer (the bundle missing or not loaded), or
        None when it is ready."""
        assert self._app is not None, "enter the reader first"
        state = self._app.state.keton
        if isinstance(state, ModelReady):
            return None
        return str(getattr(state, "reason", "the Keton bundle is not loaded"))

    async def read(self, website: str) -> ReadResult:
        """Read and classify ``website`` (a candidate's ``website_key``)."""
        assert self._client is not None, "enter the reader first"
        self._pacer.take_refusal()
        response = await self._client.post(
            "/v1/website-menu",
            json={"url": website, "options": DEFAULT_OPTIONS},
            headers={"X-KetoClub-Install-Id": INSTALL_ID},
        )
        refusal = self._pacer.take_refusal()
        if response.status_code != 200:
            reason = refusal or _reason(response)
            return ReadResult(website=website, found=False, reason=reason)
        body = response.json()
        menu = Menu.model_validate(body["menu"])
        raw_analysis = body.get("analysis")
        analysis = (
            None if raw_analysis is None else MenuAnalysed.model_validate(raw_analysis)
        )
        result = judge(website, menu, analysis, model_problem=self.model_problem)
        if not result.found:
            return result
        name = menu_file_name(website)
        self._menus_dir.mkdir(parents=True, exist_ok=True)
        (self._menus_dir / name).write_text(
            json.dumps(
                {"website": website, "menu": body["menu"], "analysis": raw_analysis},
                ensure_ascii=False,
            ),
            encoding="utf-8",
        )
        return _with(result, menu_file=name)


def _reason(response: httpx.Response) -> str:
    try:
        reason = response.json().get("reason")
    except (ValueError, AttributeError):
        reason = None
    return str(reason) if reason else f"status{response.status_code}"


def load_reads(path: Path) -> dict[str, ReadResult]:
    """Every result in ``reads.jsonl``, by website; a later line wins."""
    results: dict[str, ReadResult] = {}
    if not path.exists():
        return results
    for line in path.read_text(encoding="utf-8").splitlines():
        if line.strip():
            result = ReadResult.from_json(json.loads(line))
            results[result.website] = result
    return results


Progress = Callable[[int, int, ReadResult], None]


async def read_all(
    reader: WebsiteReader,
    candidates: Sequence[Candidate],
    reads_path: Path,
    *,
    limit: int | None = None,
    refresh: bool = False,
    progress: Progress | None = None,
) -> dict[str, ReadResult]:
    """Read each distinct website of ``candidates`` that the seed may read,
    one after another, appending each result to ``reads_path``.

    A website already in ``reads_path`` is not read again unless
    ``refresh``; ``limit`` caps how many websites this call reads.
    """
    done = {} if refresh else load_reads(reads_path)
    websites: list[str] = []
    for candidate in candidates:
        key = candidate.website_key
        if candidate.skip_reason is None and key and key not in websites:
            websites.append(key)
    todo = [website for website in websites if website not in done]
    if limit is not None:
        todo = todo[:limit]
    reads_path.parent.mkdir(parents=True, exist_ok=True)
    with reads_path.open("a", encoding="utf-8") as log:
        for index, website in enumerate(todo, start=1):
            result = await reader.read(website)
            done[website] = result
            log.write(json.dumps(result.to_json(), ensure_ascii=False) + "\n")
            log.flush()
            if progress is not None:
                progress(index, len(todo), result)
    return done
