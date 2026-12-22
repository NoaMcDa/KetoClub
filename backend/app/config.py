"""Application configuration via pydantic-settings.

All settings are read from environment variables (and from a .env file when
present).  The .env.example file lists every variable with its default and a
short description.  No setting is imported at module level outside this file;
callers use the ``get_settings`` dependency or import ``settings`` directly.
"""

import logging
from collections.abc import Iterable
from functools import lru_cache
from typing import Annotated, Any, Final, Literal, cast, get_args

from pydantic import AliasChoices, Field, SecretStr, field_validator, model_validator
from pydantic_settings import (
    BaseSettings,
    PydanticBaseSettingsSource,
    SettingsConfigDict,
)

from app.keto.models import MenuSourceName
from app.services.admin_guard import MIN_ADMIN_TOKEN_LENGTH

RENAMED_SETTINGS: Final[dict[str, str]] = {
    "VISION_MAX_IMAGES": "SCAN_MAX_PAGES",
    "VISION_MAX_IMAGE_BYTES": "SCAN_MAX_PAGE_BYTES",
}
"""Settings renamed when the scan limits were set for hosting (D35), old
name to new. An old name is still read, as an alias, with a warning naming
it at startup; the new name wins when both are set."""


def _warn_renamed(names: Iterable[str]) -> None:
    """One warning naming each old name in ``names`` and its new name."""
    renamed = sorted(name for name in names if name in RENAMED_SETTINGS)
    if renamed:
        logging.getLogger("ketoclub.config").warning(
            "settings renamed (D35), still read; use the new names: %s",
            ", ".join(f"{old} -> {RENAMED_SETTINGS[old]}" for old in renamed),
        )


def _names_in(source: PydanticBaseSettingsSource) -> list[str]:
    """The variable names an environment or ``.env`` source holds (loaded
    when it is built), upper-cased where it ignores case (the environment
    on Windows, whose names it lower-cases)."""
    names: Iterable[str] = getattr(source, "env_vars", {})
    if getattr(source, "case_sensitive", True):
        return list(names)
    return [name.upper() for name in names]


_SOURCE_NAMES: frozenset[str] = frozenset(get_args(MenuSourceName))
"""Every ``MenuSourceName``: the names ``KETON_SOURCES`` may list."""


def parse_sources(
    raw: str, setting: str = "KETON_SOURCES"
) -> frozenset[MenuSourceName]:
    """``KETON_SOURCES`` (or another source list named ``setting``, such as
    ``PREDICTION_LOG_SKIP_SOURCES``) as a set of source names (#536).

    Names are separated by commas; spaces around them are ignored, an empty
    entry is skipped, a repeated name counts once, and ``""`` is no source
    at all. An unknown name raises ``ValueError`` naming it, so a typo fails
    at startup rather than silently sending a source to the rule engine.
    """
    names = {name.strip() for name in raw.split(",") if name.strip()}
    unknown = sorted(names - _SOURCE_NAMES)
    if unknown:
        known = ", ".join(sorted(_SOURCE_NAMES))
        raise ValueError(
            f"{setting} names unknown source(s) {', '.join(unknown)}; known: {known}"
        )
    return frozenset(cast(MenuSourceName, name) for name in names)


MAP_TILE_TEMPLATE_MAX_LENGTH = 512
"""The longest tile URL template ``MAP_TILE_URL_TEMPLATE`` may be; the app
refuses a longer one too (``lib/utils/map_tiles.dart``)."""

MAP_TILE_ATTRIBUTION_MAX_LENGTH = 200
"""The longest tile credit; the app refuses a longer one too."""


def map_tile_template_problem(template: str) -> str | None:
    """What is wrong with a tile URL template, or None: it must be
    ``https`` with a host, carry ``{z}``, ``{x}`` and ``{y}``, hold no
    whitespace and be at most :data:`MAP_TILE_TEMPLATE_MAX_LENGTH`
    characters. The app checks the same rules."""
    if len(template) > MAP_TILE_TEMPLATE_MAX_LENGTH:
        return f"is longer than {MAP_TILE_TEMPLATE_MAX_LENGTH} characters"
    if any(character.isspace() for character in template):
        return "holds whitespace"
    if not template.lower().startswith("https://"):
        return "must start with https://"
    host = template[len("https://") :].split("/", 1)[0]
    if not host or "@" in host:
        return "has no host"
    for placeholder in ("{z}", "{x}", "{y}"):
        if placeholder not in template:
            return f"has no {placeholder}"
    return None


class Settings(BaseSettings):
    """Typed, validated configuration for the KetoClub backend.

    Defaults are chosen so the server starts without any .env file and serves
    the health endpoint immediately.  Production deployments set at least
    ADMIN_TOKEN, and CLASSIFIER_ENGINE with a Keton bundle.
    """

    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        case_sensitive=True,
        # A name no setting reads is ignored, with the warning below, rather
        # than refused: a .env line an older release read must not stop the
        # server, and refusing it would quote its value (perhaps a key).
        extra="ignore",
        # A refused value is never quoted in the startup error (D52): the
        # ADMIN_TOKEN length check, or any other, must not print a secret.
        hide_input_in_errors=True,
    )

    # --- Names no setting reads ---------------------------------------------
    @model_validator(mode="before")
    @classmethod
    def _warn_about_unread_settings(cls, data: Any) -> Any:
        """Logs one warning naming every input no setting reads, never its
        value: a setting an older release read, or a typo of a live one
        (``KETON_SORCES``). Each is then ignored (``extra="ignore"``) and the
        server starts without it.

        Only ``.env`` lines and explicit arguments can be unread: an
        environment variable is looked up by setting name, so the process
        environment never shows up here.
        """
        if not isinstance(data, dict):
            return data
        unread = sorted(
            name
            for name in data
            if name not in cls.model_fields and name not in RENAMED_SETTINGS
        )
        if unread:
            logging.getLogger("ketoclub.config").warning(
                "settings that nothing reads, ignored; delete them from .env: %s",
                ", ".join(unread),
            )
        return data

    @model_validator(mode="before")
    @classmethod
    def _warn_renamed_settings(cls, data: Any) -> Any:
        """Warns for every ``RENAMED_SETTINGS`` old name given as an
        argument (D35); ``.env`` and the environment are checked in
        ``settings_customise_sources``. The value is still read through
        the field's alias; this only says which name to use instead."""
        if isinstance(data, dict):
            _warn_renamed(data)
        return data

    @classmethod
    def settings_customise_sources(
        cls,
        settings_cls: type[BaseSettings],
        init_settings: PydanticBaseSettingsSource,
        env_settings: PydanticBaseSettingsSource,
        dotenv_settings: PydanticBaseSettingsSource,
        file_secret_settings: PydanticBaseSettingsSource,
    ) -> tuple[PydanticBaseSettingsSource, ...]:
        """The default sources, unchanged, after warning for any old setting
        name the environment or ``.env`` holds (D35): those sources hand
        its value on under the new name, so the validator above never sees
        the old one."""
        _warn_renamed(_names_in(env_settings) + _names_in(dotenv_settings))
        return init_settings, env_settings, dotenv_settings, file_secret_settings

    # --- Keton, the trained dish classifier (#522) ----------------------------
    # A local folder holding the Keton bundle: model.onnx (fp32),
    # tokenizer.json and model_card.json. Empty → no bundle: nothing is
    # loaded, onnxruntime is never imported, and the server answers exactly
    # as without Keton. A bundle that fails to load is logged once and
    # reported as notConfigured; the server still starts.
    MODEL_BUNDLE_PATH: str = ""
    # The pin (#520): the bundle at MODEL_BUNDLE_PATH must be keton-<this
    # version>, the card's "version" (e.g. "0.4"). Set together with
    # MODEL_BUNDLE_SHA256; both empty → no pin, nothing is hashed and the
    # bundle loads as before #520.
    MODEL_BUNDLE_VERSION: str = ""
    # The pin's checksum (#520): the sha256 of the bundle's model_card.json.
    # The card records the sha256 of model.onnx and tokenizer.json itself, so
    # this one digest covers all three files. Set → the bundle is verified at
    # startup before it loads (the 563 MB graph is hashed, off the event
    # loop); a bundle that does not match is not loaded, logged once, and
    # reported as notConfigured. Also what fetch_model_bundle.py checks.
    MODEL_BUNDLE_SHA256: str = ""
    # Where tools/fetch_model_bundle.py downloads the bundle from (#520): the
    # https address the three files are published under, each fetched as
    # <MODEL_BUNDLE_URL>/<file name>. No default and never read by the
    # server itself; refused without MODEL_BUNDLE_SHA256 and
    # MODEL_BUNDLE_VERSION, and refused unless it is https.
    MODEL_BUNDLE_URL: str = ""
    # A Hugging Face access token with read access to the private repository
    # MODEL_BUNDLE_URL points into (#520). Read by
    # tools/fetch_model_bundle.py only, never by the server itself. Sent as
    # "Authorization: Bearer <token>" and only to the host of
    # MODEL_BUNDLE_URL: never across a redirect to another host, never in a
    # log line, a reason or a repr (SecretStr). Empty → no header is sent.
    MODEL_BUNDLE_TOKEN: SecretStr = SecretStr("")
    # Most dishes in one ONNX Runtime run; a batch is padded to its longest
    # dish. 1, measured by #532: on the CPU one dish a run was the fastest
    # (batches of 8 took 24-40% longer at one thread, 16 and 32 longer
    # still) and the leanest (a batch of 32 peaked at 3.5 GiB). See
    # "Keton's latency and memory budget" in README.md.
    MODEL_BATCH_SIZE: int = 1
    # ONNX Runtime's intra-op thread count (0 lets it use every core).
    # 1, measured by #532: right for a one-vCPU host. On a bigger host set
    # it to the cores Keton may use: 2 threads ran a menu about 1.7 times
    # as fast and 4 threads about 2.5 times.
    MODEL_THREADS: int = 1
    # Which engine analyses a text menu (#527), and Keton's kill switch
    # (#536). "off": every text menu is answered by the rule engine stamped
    # notConfigured, and no bundle is loaded at startup. "keton": the
    # analysis cache, Keton, then the rule engine, for a source listed in
    # KETON_SOURCES. "keton" with no bundle loaded, or for a source not
    # listed, answers with the rule engine stamped notConfigured. Any other
    # value fails at startup.
    CLASSIFIER_ENGINE: Literal["off", "keton"] = "off"
    # The menu sources Keton answers when CLASSIFIER_ENGINE is keton (#536):
    # comma-separated MenuSourceName values ("wolt,tenbis"); spaces are
    # ignored, a repeat counts once, "" is none, and an unknown name fails at
    # startup. A plain string, because pydantic-settings would decode a list
    # field as JSON. A source not listed gets the rule engine. Read it as
    # ``keton_sources``. The default is every source with a converter
    # (``app.model.sources.CONVERTERS``), the owner's decision on #504
    # (2026-12-03): "Keton answers everything for now; we will make more
    # model versions." tabit and ontopo have no converter yet.
    KETON_SOURCES: str = "wolt,tenbis,scan,website"
    # How many Keton inferences run at once across the whole server (#527).
    # One request's dishes already run as one sorted, batched job, so extra
    # requests wait their turn instead of competing for the same cores.
    # Measured (#552, docs/KETON_BUDGET.md): on one CPU a second slot
    # answered no more menus a minute (2.38 against 2.32 at 150 dishes) and
    # delayed the first answer (43.5 s against 24.2 s), and two inferences
    # sharing a CPU each take twice as long past the deadline. On more
    # cores, raise MODEL_THREADS before this.
    MODEL_MAX_CONCURRENT_INFERENCES: Annotated[int, Field(ge=1)] = 1
    # The latest a Keton inference may start, in seconds from the start of
    # the request's Keton step (#552). A request still waiting for an
    # inference slot then answers at once with the rule engine stamped
    # timeout: not cached, counted as queue_timeout. A free slot is taken
    # whatever the time, and a running inference is never
    # interrupted, so the latest answer is this plus one menu's run. 45:
    # with a capped menu on the 1-vCPU estimate (40 s at 110 dishes,
    # docs/DEPLOY_CLOUD_RUN.md section 14) that is about 85 s, under the
    # app's 120 s wait.
    KETON_DEADLINE_SECONDS: Annotated[float, Field(ge=1)] = 45
    # The most dishes of one menu Keton reads (#552, D59): the first this
    # many, in menu order. The rest take the rule engine's verdict inside
    # the Keton analysis, as a dish whose input did not validate does, and
    # are counted. 110 (D59, raised from #552's 100 by the owner's decision
    # of 2026-12-16): a 110-dish menu took at most 20.1 s alone on one
    # logical processor here, 40.1 s on the 1-vCPU estimate (twice that),
    # inside the deadline; 120 took up to 28.3 s (56.6 s), past it. 86% of
    # 728 Wolt menus have no more. Measure it again on Cloud Run after the
    # first deploy (docs/DEPLOY_CLOUD_RUN.md, step 11).
    KETON_MAX_DISHES: Annotated[int, Field(ge=1)] = 110
    # The second pass (D38): a live answer that left dishes past
    # KETON_MAX_DISHES to the rule engine also carries an improvement
    # ticket, and a background job judges those dishes with Keton, writes
    # the whole analysis to the analysis cache and answers it at
    # GET /v1/scan/improvements/{id}. On by default, unlike most switches
    # here, by the owner's decision of 2026-12-08: it costs only this
    # server's CPU, and only when no live request wants Keton (it never
    # queues for a slot, and holds one for at most KETON_MAX_DISHES
    # dishes at a time). Off: every answer is exactly what it was before.
    KETON_BACKGROUND_TAIL: bool = True
    # The most menu jobs waiting. A capped answer past it carries no
    # ticket and keeps its rules verdicts. Each holds one menu (a
    # /v1/classify body is at most 768 KiB), so 20 hold at most 15 MiB.
    KETON_TAIL_MAX_QUEUE: Annotated[int, Field(ge=0)] = 20
    # The longest one menu job may run, waiting for idle slots included,
    # in seconds; past it the job is failed. 1800: a 1000-dish menu is ten
    # 100-dish inferences, about 6 minutes on the 1-vCPU estimate.
    KETON_TAIL_JOB_TIMEOUT_SECONDS: Annotated[float, Field(gt=0)] = 1800
    # How long a finished menu job's answer is kept, in seconds. The app
    # follows a job for 30 minutes; the analysis cache keeps the result
    # for ANALYSIS_CACHE_TTL_SECONDS whatever this says.
    KETON_TAIL_RESULT_TTL_SECONDS: Annotated[int, Field(ge=1)] = 3600

    # --- Keton's prediction log (#535, D47) -----------------------------------
    # Off by default. True (with CLASSIFIER_ENGINE keton) → every fresh Keton
    # answer is written as ONE document of the store's
    # "predictions" (STORE_BACKEND: a Firestore collection, or the SQL
    # table): every dish's input, Keton's raw output and verdict, the
    # bundle version, the menu source and a time, never an install id.
    # Replaces MONGODB_URI (the owner's decision in #649, 2026-12-13: the log
    # lives in Firestore and is deleted after 90 days).
    PREDICTION_LOG_ENABLED: bool = False
    # How many days a prediction document is kept: its expires_at is the
    # time it was written plus this. Firestore's TTL policy deletes it after
    # that (within a day or so); the SQL store's hourly purge does there.
    PREDICTION_LOG_RETENTION_DAYS: Annotated[int, Field(ge=1)] = 90
    # The longest one write may take, in seconds. A write past it is
    # dropped and counted as failed.
    PREDICTION_LOG_TIMEOUT_SECONDS: Annotated[float, Field(gt=0)] = 5.0
    # The longest an answer waits for its write, in seconds (#772); a slower
    # write goes on behind it. 0: never waits, which loses records on a host
    # that stops the CPU between requests (Cloud Run).
    PREDICTION_LOG_WAIT_SECONDS: Annotated[float, Field(ge=0)] = 1.0
    # Sources whose predictions are NOT logged (open point of #535): comma-
    # separated MenuSourceName values, parsed like KETON_SOURCES. Default:
    # none, so a pasted menu ("scan") is logged like any other source; set
    # "scan" to leave typed or pasted text out of the log.
    PREDICTION_LOG_SKIP_SOURCES: str = ""

    # --- Dish facts from a paid model (D64) -----------------------------------
    # POST /v1/facts: a menu's dishes read into diet-neutral facts, which the
    # app turns into verdicts for the preferences a person chose. "off" (the
    # default, and the kill switch): the route answers 503 notConfigured and
    # nothing is sent or read. "model": FACTS_MODEL reads them, for money.
    # Restaurant dish text, headings and options leave this server then; no
    # install id, address, venue or place does.
    FACTS_ENGINE: Literal["off", "model"] = "off"
    # The model: a "name" in app/facts_model/prices.json, which says where it
    # answers, what it costs and which environment variable holds its key.
    # Required when FACTS_ENGINE is model; an unknown name fails at startup.
    # There is no default: the bake-off chooses it (docs/FACT_BAKEOFF.md).
    # The key is no setting: it is read from the process's environment (not
    # from .env) when a request is sent, and is never kept.
    FACTS_MODEL: str = ""
    # The most the model may cost in one UTC calendar month, in US dollars,
    # at the price table's prices. The month's spend is in the store, so a
    # restart does not start it again. Before each request its highest
    # possible cost is held; when that does not fit, nothing is sent: 503
    # budgetSpent, except for a menu whose facts are cached. One warning log
    # line at 80%. 0 sends nothing. Set the provider's own limit as well.
    FACTS_MONTHLY_BUDGET_USD: Annotated[float, Field(ge=0, allow_inf_nan=False)] = 10.0
    # Per-install-ID limits on menus read by the model; a cached menu spends
    # nothing. 30 a day: a diner opens a few menus, and the store keeps each.
    FACTS_RATE_LIMIT_PER_MINUTE: Annotated[int, Field(ge=1)] = 3
    FACTS_RATE_LIMIT_PER_DAY: Annotated[int, Field(ge=1)] = 30
    # How long a menu's facts are kept: 90 days. Facts do not go stale: a
    # changed dish is another key, and so are another model, prompt or
    # record version. The time is there so that a menu nobody opens any more
    # leaves, and each day it is longer is a day a menu is not paid for again.
    FACTS_CACHE_TTL_SECONDS: Annotated[int, Field(ge=1)] = 7_776_000
    # Dishes in one request. Every request carries the instructions again
    # (about 6,500 tokens), so fewer dishes cost more a dish; more take
    # longer, and a reply cut off at FACTS_MAX_OUTPUT_TOKENS loses them all.
    # A guess until the chosen model is measured, like the three below.
    FACTS_BATCH_DISHES: Annotated[int, Field(ge=1, le=100)] = 25
    # The most dishes of one menu the model reads, in menu order; the rest
    # are "unread". It bounds what one menu can cost.
    FACTS_MAX_DISHES: Annotated[int, Field(ge=1)] = 300
    # The output cap of one request, thinking included. All of it is held
    # from the month's budget while the request runs.
    FACTS_MAX_OUTPUT_TOKENS: Annotated[int, Field(ge=1000)] = 16_000
    # The longest one POST /v1/facts may take, in seconds: under the app's
    # 120 s wait. What is not read by then is "unread" and asked for when
    # the menu is opened again.
    FACTS_DEADLINE_SECONDS: Annotated[float, Field(gt=0)] = 100
    # Requests to the model at once, across the server.
    FACTS_MAX_CONCURRENT_REQUESTS: Annotated[int, Field(ge=1)] = 6

    # --- Scans (D15, D33, D35; #506) -------------------------------------------
    # Bounds on the pages of POST /v1/scan, chosen for hosting (D35): six
    # pages of 3 MiB, base64-encoded in one JSON body, are about 24 MiB,
    # under the 32 MiB a Cloud Run request may carry. More pages → 422; a
    # page over SCAN_MAX_PAGE_BYTES once decoded → 413 tooLarge; a body over
    # what the two allow → 413 payloadTooLarge. The app keeps every page
    # under the same numbers (lib/utils/constants.dart maxScanPages and
    # maxScanPageBytes, pinned equal by tests/test_scan_limits.py): a
    # photograph is about 300 KB once picked, and a PDF over the page cap is
    # shrunk on the device. Renamed from VISION_MAX_IMAGES and
    # VISION_MAX_IMAGE_BYTES, which are still read (RENAMED_SETTINGS).
    SCAN_MAX_PAGES: int = Field(
        default=6,
        ge=1,
        validation_alias=AliasChoices("SCAN_MAX_PAGES", "VISION_MAX_IMAGES"),
    )
    SCAN_MAX_PAGE_BYTES: int = Field(
        default=3 * 1024 * 1024,
        ge=1,
        validation_alias=AliasChoices("SCAN_MAX_PAGE_BYTES", "VISION_MAX_IMAGE_BYTES"),
    )
    # Tesseract 5, which reads photographed pages and PDF pages with no text
    # layer (D33, #505): the executable's full path, or a name on PATH. Empty
    # → no such page can be read, so a scan of photographs answers 503
    # notConfigured, while a PDF whose pages carry text is still read. A
    # command that cannot be found is logged once at startup and treated as
    # empty. Windows: the full path to tesseract.exe; Debian: "tesseract",
    # after `apt install tesseract-ocr tesseract-ocr-heb`.
    TESSERACT_CMD: str = ""
    # The directory holding heb.traineddata and eng.traineddata. Empty (the
    # default) → the tessdata_best pair, the owner's choice of 2026-12-16
    # (#571, D36), from backend/tessdata_best (/srv/tessdata_best in the
    # image), which tools/fetch_tessdata.py fills and app/reading/tessdata.py
    # pins; if that folder lacks either file, Tesseract's own models
    # (tessdata_fast on Debian), with a warning at startup.
    TESSDATA_DIR: str = ""
    # How long Tesseract may take over one page, in seconds. A page past it
    # adds nothing to the menu; the scan answers with what the others gave.
    # With tessdata_best the slowest page measured took 19 s on a quiet
    # desktop core (#571); on a slower or shared core set 60.
    OCR_PAGE_TIMEOUT_SECONDS: Annotated[float, Field(gt=0)] = 30
    # How many scans are read at once across the server. A photographed page
    # keeps one core busy for about five seconds with tessdata_best, a dense
    # one up to twenty (#571), and one scan's pages are read one after
    # another, so a second scan waits its turn rather than competing for the
    # same core.
    SCAN_MAX_CONCURRENT_READS: Annotated[int, Field(ge=1)] = 1
    # How many scans may wait for their turn; one more is 503 busy (#769). A
    # waiting scan holds its decoded pages, at most SCAN_MAX_PAGES x
    # SCAN_MAX_PAGE_BYTES (18 MiB), and a request still arriving its body
    # (24 MiB), so on Cloud Run no request holds more than the 24 MiB its
    # memory was chosen for (deploy/cloud-run/config.sh, CONCURRENCY).
    SCAN_MAX_WAITING: Annotated[int, Field(ge=0)] = 2
    # The longest a scan waits for its turn, in seconds; past it 503 busy
    # (#764), which the app shows as the server being unavailable.
    SCAN_MAX_WAIT_SECONDS: Annotated[float, Field(gt=0)] = 30
    # One scan's time, in seconds, its wait included (#764). A read still
    # going then is stopped and answers with the pages it has read (504
    # timeout with no dish). 75: the app waits 120 s, and Keton may need 40
    # of them on the 1-vCPU estimate (KETON_MAX_DISHES).
    SCAN_DEADLINE_SECONDS: Annotated[float, Field(gt=0)] = 75
    # The second reader for photographed pages (#561, #564): ``tesseract``
    # (the default) runs no Surya code at all; ``surya`` builds a Surya
    # reader (app.reading.surya) for the background job (#567) to call. Off
    # by default because Surya takes minutes a page on a CPU (#562) and
    # carries Datalab's licence (#563). POST /v1/scan never waits for it.
    SCAN_PHOTO_READER: Literal["tesseract", "surya"] = "tesseract"
    # Where a running llama-server serving Surya 2.5 answers, e.g.
    # http://127.0.0.1:8094 (its root; a trailing /v1 is accepted). The
    # backend never starts that server: it only sends it HTTP. Required when
    # SCAN_PHOTO_READER is surya, ignored otherwise.
    SURYA_SERVER_URL: str = ""
    # How long Surya may take over one page, both attempts together, in
    # seconds. #505 measured 200-490 s a page on eight desktop cores; a page
    # past it is read by Tesseract instead and marked partly read.
    SURYA_PAGE_TIMEOUT_SECONDS: Annotated[float, Field(gt=0)] = 600

    # --- Scan improvement jobs (#567) ------------------------------------------
    # Read only when SCAN_PHOTO_READER is surya. The jobs live in this
    # process's memory: a restart loses queued and finished ones, whose ids
    # then answer 404, and the app keeps the first reading.
    # How many jobs run at once. 1: Surya keeps every core of the host busy
    # for minutes a page (#561), so a second job would only slow the first.
    SCAN_IMPROVE_WORKERS: Annotated[int, Field(ge=1)] = 1
    # The most jobs waiting for a worker. A scan past it gets no improvement
    # field (never an error) and keeps its first reading. 5: a six-page job
    # takes up to about 50 minutes on 8 cores (490 s a page), so a fifth job
    # waits hours already, and each waiting job holds its pages (at most
    # SCAN_MAX_PAGES x SCAN_MAX_PAGE_BYTES, 18 MiB) in memory.
    SCAN_IMPROVE_MAX_QUEUE: Annotated[int, Field(ge=0)] = 5
    # The longest one job may run, in seconds; past it the job is failed and
    # the reader is asked to stop at its next page. 3600: six pages at the
    # slowest measured 490 s, with room to spare.
    SCAN_IMPROVE_JOB_TIMEOUT_SECONDS: Annotated[float, Field(gt=0)] = 3600
    # How long a finished (done or failed) job's answer is kept, in seconds;
    # after it the id answers 404. 24 hours: a user who closed the app gets
    # the better reading when they reopen the menu the same day.
    SCAN_IMPROVE_RESULT_TTL_SECONDS: Annotated[int, Field(ge=1)] = 86400
    # Per-install, minute-window-only limit on GET
    # /v1/scan/improvements/{id}. The app polls once every 20 s (3 a minute);
    # 30 leaves room for several scans polled at once, so a poll is never
    # refused.
    SCAN_IMPROVE_STATUS_RATE_LIMIT_PER_MINUTE: Annotated[int, Field(ge=1)] = 30

    # Fix misread Hebrew words in what Tesseract reads (#570): a word the
    # food lexicon (app/reading/word_fix_lexicon.json) does not know is
    # replaced by the nearest food word when they differ only by letters
    # that look alike. Numbers, prices, Latin words and a PDF's text layer
    # are never touched. Off by default: the research of 4 December 2026
    # measured 1 to 2 points of Keton agreement on photographs and a few
    # words damaged for every hundred fixed; see docs/OCR_RESEARCH.md for
    # the served reader's own numbers before turning it on.
    SCAN_WORD_FIX: bool = False

    # --- Website menus (D19, #181) --------------------------------------------
    # The User-Agent every POST /v1/website/fetch request sends: it names the
    # fetcher (robots.txt token ``ketoclubbot``) and a contact URL, so a site
    # owner can see who read the page and how to opt out.
    WEBSITE_USER_AGENT: str = (
        "KetoClubBot/1.0 (+https://github.com/NoaMcDa/KetoClub; menu reader)"
    )
    # Size caps. A page over the HTML cap is not a menu page. A PDF menu is
    # downloaded up to the PDF cap (D35): POST /v1/website-menu reads it here,
    # within the reader's own page caps, and nothing that size is uploaded
    # (POST /v1/website/fetch hands it to a phone, which shrinks it to a scan
    # page before /v1/scan). The app's websiteMaxPdfBytes is the same number.
    WEBSITE_MAX_HTML_BYTES: int = 2 * 1024 * 1024
    WEBSITE_MAX_PDF_BYTES: int = 32 * 1024 * 1024
    # robots.txt is read up to this many bytes (RFC 9309 asks for at least
    # 500 KiB) and cached per host, in memory, for this long.
    WEBSITE_MAX_ROBOTS_BYTES: int = 512 * 1024
    WEBSITE_ROBOTS_TTL_SECONDS: int = 3600
    # Fetches per site, across every install, in any 60 s: one paste costs at
    # most two (the page and the menu page it links to).
    WEBSITE_HOST_RATE_LIMIT_PER_MINUTE: int = 6
    # Fetches per install in any 60 s, so the route is no open proxy.
    WEBSITE_RATE_LIMIT_PER_MINUTE: int = 10
    # One deadline for a whole fetch, in seconds (#269): every redirect hop,
    # its robots.txt and every body read. The 15 s read timeout bounds a
    # single read only, so a server dripping a byte at a time could otherwise
    # hold a request open indefinitely. Past it → 504 timeout.
    WEBSITE_FETCH_DEADLINE_SECONDS: float = 20.0
    # How long parsing one fetched page or robots.txt may take in its worker
    # thread before the request answers 504 timeout (#268). The parsers are
    # linear, so a 2 MB page takes well under a second; this is the backstop.
    WEBSITE_PARSE_BUDGET_SECONDS: float = 10.0

    # --- Place search (#449) --------------------------------------------------
    # POST /v1/places/search turns a typed street into coordinates through
    # Photon (OpenStreetMap data, no key). When false the router is not
    # mounted at all, so the route answers 404 like any unknown path.
    PLACE_SEARCH_ENABLED: bool = True
    # Photon host. Never taken from a request, so a misconfigured client
    # cannot point the server at an arbitrary host.
    GEOCODER_BASE_URL: str = "https://photon.komoot.io"
    # The User-Agent every geocoder request sends: it names the caller and a
    # contact URL, so Photon's operators can see who is calling. Their public
    # instance asks only that request volumes stay reasonable; it names no
    # User-Agent rule.
    GEOCODER_USER_AGENT: str = (
        "KetoClub/1.0 (+https://github.com/NoaMcDa/KetoClub; place search)"
    )
    # Per-install-ID, minute-window-only limit on POST /v1/places/search; no
    # daily cap.
    PLACE_SEARCH_RATE_LIMIT_PER_MINUTE: int = 20

    # --- Menu store (#310) -----------------------------------------------------
    # POST /v1/menus and GET /v1/menus/{source}/{platform_id}: an anonymous
    # shared store of opened menus, keyed by venue and never by install id;
    # scanned, pasted and website menus only, never Wolt or 10bis (D39).
    # When false the menus router is not mounted at all, so both routes
    # answer 404 like any unknown path.
    MENU_STORE_ENABLED: bool = True
    # Largest POST /v1/menus body in bytes (1 MiB), checked against
    # Content-Length and the body actually read.  Over it → 413
    # payloadTooLarge before any parsing.
    MENU_STORE_MAX_BODY_BYTES: int = 1_048_576
    # The server-wide cap on menu-store writes (D56, #705), across every
    # client and install id: uploads to POST /v1/menus, and the copy
    # /v1/website-menu keeps of the menu it read, in any hour and in any
    # day (both windows slide). Sized to Firestore's free tier of 20,000
    # writes a day: an upload writes 4 to 6 documents, so 3,300 uploads are
    # at most 19,800 writes (D56, amended by D60). Past either →
    # POST /v1/menus is 429 storeRateLimited, and /v1/website-menu answers
    # without storing. At 80% of either, one warning log line ("menus store
    # writes near cap"). In memory: at most one instance runs (#666), and a
    # restart starts it again from zero (#172). The operator's seed is not
    # counted.
    MENU_STORE_WRITES_PER_HOUR: Annotated[int, Field(ge=1)] = 500
    MENU_STORE_WRITES_PER_DAY: Annotated[int, Field(ge=1)] = 3300

    # --- The map's restaurants (#652) ------------------------------------------
    # GET /v1/restaurants?bbox=... and GET /v1/restaurants/{source}/{id}: the
    # stored menus that have coordinates, for a map. When false the router is
    # not mounted at all, so both routes answer 404 like any unknown path.
    RESTAURANTS_ENABLED: bool = True
    # Per-install-ID, minute-window-only limit on both routes together; no
    # daily cap. A map pans and zooms, and each move is one area query.
    RESTAURANTS_RATE_LIMIT_PER_MINUTE: int = 60
    # GET /v1/map/tiles/{cell} and GET /v1/map/clusters/{cell4} (D47),
    # mounted with the routes above: a per-install-ID, minute-window-only
    # limit on both together. A screen asks for at most 12 cells, so 240
    # is 20 screens a minute; a 304 counts like a 200.
    MAP_TILES_RATE_LIMIT_PER_MINUTE: Annotated[int, Field(ge=1)] = 240
    # How long one instance keeps a tile's or cluster cell's answer in
    # memory, in seconds. An upload through this instance forgets the cells
    # it changed at once; another instance's (there is at most one on
    # Cloud Run, #666) shows within this time.
    MAP_TILES_CACHE_SECONDS: Annotated[float, Field(ge=0)] = 600
    # The map's background tiles (D63): what GET /v1/map/config tells the
    # app, so the provider changes without an app update. Empty (the
    # default): the route answers nulls and the app uses its own source
    # (OpenStreetMap's tiles, or the build's KETOCLUB_MAP_TILE_URL). Set:
    # an https template with {z}, {x} and {y}, and the credit the provider
    # requires, which must be set too (checked at startup). On the web the
    # new host must also be in the build's CSP (KETOCLUB_MAP_TILE_ALT_URLS).
    MAP_TILE_URL_TEMPLATE: str = ""
    MAP_TILE_ATTRIBUTION: str = ""

    # --- Dish confirmations (#656) ----------------------------------------------
    # POST /v1/confirmations and GET /v1/confirmations/{source}/{id}: "I
    # ordered this and it worked", counted per dish of a restaurant on the
    # map, with no account and no identifier kept (app/confirmations). When
    # false the router is not mounted at all, so both paths answer 404.
    CONFIRMATIONS_ENABLED: bool = True
    # Per-install-ID limits on POST /v1/confirmations: a diner confirms the
    # few dishes of one meal at a time, and a repeat counts nothing anyway.
    CONFIRMATIONS_RATE_LIMIT_PER_MINUTE: Annotated[int, Field(ge=1)] = 10
    CONFIRMATIONS_RATE_LIMIT_PER_DAY: Annotated[int, Field(ge=1)] = 60
    # Per-install-ID, minute-window-only limit on the GET: one per menu
    # opened from the map.
    CONFIRMATIONS_READ_RATE_LIMIT_PER_MINUTE: Annotated[int, Field(ge=1)] = 60

    # --- Accounts for contributors (D50, #658) ---------------------------------
    # GET, PUT and DELETE /v1/me: the signed-in contributor's own profile
    # (a nickname or anonymous). The only routes that accept an
    # Authorization header: "Bearer <Firebase ID token>". When false the
    # router is not mounted at all, so the paths answer 404.
    ACCOUNTS_ENABLED: bool = True
    # The Firebase project whose ID tokens this server accepts (the token's
    # audience and issuer). Empty → every account route answers 503
    # notConfigured and firebase-admin is never imported. Deleting an
    # account also deletes its Firebase Auth user, which needs Application
    # Default Credentials allowed to manage that project's users (Cloud
    # Run's service account, docs/ACCOUNTS_SETUP.md).
    FIREBASE_PROJECT_ID: str = ""
    # Per-install-ID, minute-window-only limit on the account routes
    # together, spent before the token is verified; no daily cap.
    ACCOUNT_RATE_LIMIT_PER_MINUTE: int = 20

    # --- Moderation (#660) -------------------------------------------------------
    # POST /v1/reports (a diner reports a restaurant on the map or a shown
    # contribution) and the operator's review queue under /v1/admin/
    # (ADMIN_TOKEN). When false neither router is mounted: the paths are a
    # plain 404.
    MODERATION_ENABLED: bool = True
    # Per-install-ID limits on reports, both windows. A report needs no
    # account, so these are what stop one install from flooding the queue;
    # the id is then dropped, never stored beside the report (D24).
    REPORT_RATE_LIMIT_PER_MINUTE: Annotated[int, Field(ge=1)] = 5
    REPORT_RATE_LIMIT_PER_DAY: Annotated[int, Field(ge=1)] = 30
    # How long a queue item may wait for the operator: the owner reviews
    # within 48 hours (#649). The queue shows each item's due time and
    # whether it is overdue.
    MODERATION_REVIEW_HOURS: Annotated[int, Field(ge=1)] = 48
    # The owner's reminder (D63): POST /v1/moderation/overdue-check, called
    # daily by Cloud Scheduler, reads the queue at most this often in each
    # instance and logs one line the email alert matches when anything is
    # overdue.
    MODERATION_REMINDER_MIN_INTERVAL_SECONDS: Annotated[int, Field(ge=1)] = 3600
    # Suggestions from signed-in diners (#662): per install id, on top of
    # the account routes' own limit.
    SUGGESTION_RATE_LIMIT_PER_MINUTE: Annotated[int, Field(ge=1)] = 5
    SUGGESTION_RATE_LIMIT_PER_DAY: Annotated[int, Field(ge=1)] = 30

    # --- Firebase App Check (D52, control 3) ------------------------------------
    # What the writes (POST /v1/menus, PUT /v1/me) do with the app's
    # X-Firebase-AppCheck token (app/services/app_check.py). "off" (the
    # default): nothing, the header is not read. "monitor": every write's
    # token is verified and counted in GET /v1/admin/metrics (app_check),
    # nothing is refused. "enforce-writes": a write without a valid token is
    # 401 appCheckRequired. Reads and scans are never checked. Any mode but
    # "off" needs FIREBASE_PROJECT_ID (the tokens' audience).
    APP_CHECK_MODE: Literal["off", "monitor", "enforce-writes"] = "off"

    # --- Host header (#271) -----------------------------------------------------
    # Comma-separated host names a request's Host header may carry (any port).
    # Anything else is 400 invalidHost before a route runs. Without it a web
    # page could point its own domain at 127.0.0.1 (DNS rebinding) and call
    # this server as if it were same-origin, which CORS cannot stop. Add the
    # machine's LAN address when phones reach it over Wi-Fi (#99), and the
    # public host name on a hosted deploy (#171). "*.example.com" admits
    # subdomains; "*" alone turns the check off. IPv6 literals in brackets.
    ALLOWED_HOSTS: str = "localhost,127.0.0.1,[::1]"

    # --- Store (D47) -----------------------------------------------------------
    # Where the menu store, the map, the analysis cache and the prediction
    # log live. "sql" (the default): SQLAlchemy over DATABASE_URL, for local
    # development and the tests. "firestore": Google Firestore, the cloud's
    # store; the backend is its only reader and writer (app/store/).
    STORE_BACKEND: Literal["sql", "firestore"] = "sql"
    # The Google Cloud project holding the Firestore database. Empty → the
    # client library's own default (on Cloud Run, the service's project).
    FIRESTORE_PROJECT: str = ""
    # The Firestore database id; "(default)" is the project's first one.
    FIRESTORE_DATABASE: str = "(default)"
    # One bound, in seconds, on each Firestore call (a transaction's retries
    # included).
    FIRESTORE_TIMEOUT_SECONDS: Annotated[float, Field(gt=0)] = 10.0

    # --- Database -------------------------------------------------------------
    DATABASE_URL: str = "sqlite:///./ketoclub.db"

    # --- CORS -----------------------------------------------------------------
    # Flutter's dev server picks a random port, so we allow any
    # localhost / 127.0.0.1 port.  Tighten for a public host.
    CORS_ORIGIN_REGEX: str = r"^https?://(localhost|127\.0\.0\.1)(:\d+)?$"

    # --- Auth -----------------------------------------------------------------
    # Bearer token for /v1/admin/* routes.  Absent → those routes return 503.
    # Set, it must be at least 32 characters (D52), or the server refuses to
    # start (the error never quotes it): `python -c "import secrets;
    # print(secrets.token_urlsafe(32))"` makes one. 5 wrong tokens from one
    # address in 15 minutes block that address from /v1/admin/* for 15
    # minutes (429), with one warning log line naming neither.
    ADMIN_TOKEN: str = ""

    # --- Cache TTLs -----------------------------------------------------------
    # The D25 analysis cache (#333): one complete Keton analysis per menu
    # digest, bundle version and copy, and schema version (no options,
    # #552). A week: a menu's dish text rarely changes, and a changed one is
    # a different digest.
    ANALYSIS_CACHE_TTL_SECONDS: int = 604800

    # --- Rate limits ----------------------------------------------------------
    # Per-address limits (D52, split in two by D59), beside the per-install
    # buckets below: requests from one network address in any 60 s, the same
    # for every user. Over either → 429 rateLimited. The address lives in
    # memory only, as a keyed digest, for at most one minute. Many phones
    # behind one carrier NAT share an address, so keep both well above one
    # person's use. Which route spends which bucket is written down in
    # app/services/ip_rate_limit.py (ROUTE_BUCKETS).
    # The light reads: the map's tiles and clusters (a screen asks for up
    # to 12), a restaurant or a stored menu, a scan's status, GET /v1/me,
    # GET /v1/suggestions (and /mine), GET /v1/confirmations, the health
    # check and the other cheap GETs.
    IP_LIGHT_RATE_LIMIT_PER_MINUTE: Annotated[int, Field(ge=1)] = 600
    # Every other request: an analysis (/v1/classify, /v1/text-menu), a scan,
    # a website read, a street search, every write (POST /v1/menus,
    # POST /v1/reports, POST /v1/suggestions, POST /v1/confirmations, PUT
    # and DELETE /v1/me), every
    # operator route under /v1/admin (each one a try at ADMIN_TOKEN), and
    # any request no route answers.
    IP_RATE_LIMIT_PER_MINUTE: Annotated[int, Field(ge=1)] = 120
    # Which X-Forwarded-For entry, counted from the right, is the client's
    # address (D52, app/services/client_ip.py). A client may write its own
    # entries; each proxy appends the address it saw, so only the right-hand
    # end can be believed. 1 (the default): the last entry, which Cloud
    # Run's front end appends on a *.run.app URL. 2: behind an external
    # Application Load Balancer, which appends "<client>, <balancer>". 0:
    # never read the header, use the socket peer: for a server with no proxy
    # in front, where the header is the client's own word. With no header
    # (or too few entries) the socket peer is used. UNVERIFIED on a real
    # Cloud Run service: check it on the first deployment (backend/README.md).
    FORWARDED_FOR_CLIENT_POSITION: Annotated[int, Field(ge=0)] = 1
    # Per-install-ID limits on the write endpoints (#101): the menu store's
    # POST /v1/menus (#310).
    RATE_LIMIT_PER_MINUTE: int = 5
    RATE_LIMIT_PER_DAY: int = 40
    # Per-install-ID limit on Keton analyses (#527): spent only when an
    # inference is about to run, never on an analysis-cache hit and never for
    # a rules-only result. An empty bucket is the rule engine stamped
    # rateLimited, never a 429. Measured (#552,
    # docs/KETON_BUDGET.md): 3 a minute is what one instance answers within
    # the deadline on the 1-vCPU estimate (6.28 60-dish menus a minute on
    # one logical processor here, halved; a fourth menu at once would start
    # past the deadline). 180 a day is an hour of that: Keton costs no
    # money, so the day cap only stops one install from holding the one
    # instance all day.
    KETON_RATE_LIMIT_PER_MINUTE: int = 3
    KETON_RATE_LIMIT_PER_DAY: int = 180
    # Per-install-ID limit on answers of the rule engine (#761): with
    # CLASSIFIER_ENGINE=off every analysis, with Keton every one it could not
    # give. Past it → 429 rateLimited, and the app judges the menu with its
    # own rule engine. 20 a minute is more menus than one person opens.
    RULES_RATE_LIMIT_PER_MINUTE: Annotated[int, Field(ge=1)] = 20
    RULES_RATE_LIMIT_PER_DAY: Annotated[int, Field(ge=1)] = 400
    # The most dishes a menu may hold to be analysed at all (#761); more is
    # 413 tooLarge, on which the app judges it itself. A pasted menu and a
    # website's are cut at 1,000 (maxAnalysedDishes) before they get here.
    CLASSIFY_MAX_DISHES: Annotated[int, Field(ge=1)] = 2000
    # Largest POST /v1/classify body in bytes (768 KiB), checked against
    # Content-Length and the body actually read. Over it → 413
    # payloadTooLarge before any parsing.
    CLASSIFY_MAX_BODY_BYTES: int = 786_432
    # Largest POST /v1/text-menu body in bytes (1.25 MiB, #689): the text's
    # 100,000 characters, even each one JSON-escaped as a surrogate pair
    # (12 bytes), plus the options. Over it → 413 payloadTooLarge before
    # any parsing.
    TEXT_MENU_MAX_BODY_BYTES: int = 1_310_720
    # Largest body in bytes (64 KiB, #689) of a route whose body is a short
    # query, a URL and its options, or a profile: POST /v1/places/search,
    # /v1/website/fetch and /v1/website-menu, and PUT /v1/me. A 2,048-
    # character URL, every character JSON-escaped, is well under it. Over
    # it → 413 payloadTooLarge before any parsing.
    QUERY_MAX_BODY_BYTES: int = 65_536

    @property
    def allowed_hosts(self) -> list[str]:
        """``ALLOWED_HOSTS`` as a list, lower-cased, blanks dropped."""
        return [
            host.strip().lower()
            for host in self.ALLOWED_HOSTS.split(",")
            if host.strip()
        ]

    @field_validator("ADMIN_TOKEN")
    @classmethod
    def _admin_token_long_enough(cls, value: str) -> str:
        """Refuses an ``ADMIN_TOKEN`` that is set but shorter than
        ``MIN_ADMIN_TOKEN_LENGTH`` at startup (D52). Blank is unset: the
        admin routes answer 503. The message never quotes the token."""
        token = value.strip()
        if token and len(token) < MIN_ADMIN_TOKEN_LENGTH:
            raise ValueError(
                f"ADMIN_TOKEN is set but shorter than {MIN_ADMIN_TOKEN_LENGTH} "
                "characters; make a longer one or leave it empty"
            )
        return value

    @property
    def keton_selected(self) -> bool:
        """True when ``CLASSIFIER_ENGINE`` is ``keton``. Keton answers only
        when a bundle is loaded as well (``app.state.keton``)."""
        return self.CLASSIFIER_ENGINE == "keton"

    @model_validator(mode="after")
    def _app_check_needs_a_project(self) -> "Settings":
        """Refuses an ``APP_CHECK_MODE`` other than ``off`` with no
        ``FIREBASE_PROJECT_ID`` at startup (D52): no token could be checked,
        so monitoring would count nothing and enforcing would refuse every
        write."""
        if self.APP_CHECK_MODE != "off" and not self.FIREBASE_PROJECT_ID.strip():
            raise ValueError(
                f"APP_CHECK_MODE={self.APP_CHECK_MODE} needs FIREBASE_PROJECT_ID"
            )
        return self

    @model_validator(mode="after")
    def _facts_need_a_model(self) -> "Settings":
        """Refuses ``FACTS_ENGINE=model`` with no ``FACTS_MODEL`` at startup
        (D64). Whether the price table has the name is checked where the
        extractor is built (``app.services.facts_extract``): the image's
        bundle stage reads these settings without that table."""
        if self.FACTS_ENGINE == "model" and not self.FACTS_MODEL.strip():
            raise ValueError("FACTS_ENGINE=model needs FACTS_MODEL")
        return self

    @model_validator(mode="after")
    def _map_tiles_are_usable(self) -> "Settings":
        """Refuses a ``MAP_TILE_URL_TEMPLATE`` the app could not use at
        startup (D63): not ``https``, without ``{z}``, ``{x}`` and ``{y}``,
        longer than :data:`MAP_TILE_TEMPLATE_MAX_LENGTH`, or with no
        ``MAP_TILE_ATTRIBUTION`` (a provider's credit is always shown)."""
        template = self.MAP_TILE_URL_TEMPLATE.strip()
        if not template:
            return self
        problem = map_tile_template_problem(template)
        if problem is not None:
            raise ValueError(f"MAP_TILE_URL_TEMPLATE {problem}")
        attribution = self.MAP_TILE_ATTRIBUTION.strip()
        if not attribution or len(attribution) > MAP_TILE_ATTRIBUTION_MAX_LENGTH:
            raise ValueError(
                "MAP_TILE_URL_TEMPLATE needs MAP_TILE_ATTRIBUTION, the "
                f"provider's credit (1 to {MAP_TILE_ATTRIBUTION_MAX_LENGTH} "
                "characters)"
            )
        return self

    @model_validator(mode="after")
    def _surya_needs_a_server(self) -> "Settings":
        """Refuses ``SCAN_PHOTO_READER=surya`` with no http(s)
        ``SURYA_SERVER_URL`` at startup (#564): the reader would have
        nothing to talk to."""
        if (
            self.SCAN_PHOTO_READER == "surya"
            and not self.SURYA_SERVER_URL.strip()
            .lower()
            .startswith(("http://", "https://"))
        ):
            raise ValueError(
                "SCAN_PHOTO_READER=surya needs SURYA_SERVER_URL (http:// or https://)"
            )
        return self

    @property
    def surya_selected(self) -> bool:
        """True when ``SCAN_PHOTO_READER`` is ``surya`` (#564)."""
        return self.SCAN_PHOTO_READER == "surya"

    @field_validator("KETON_SOURCES")
    @classmethod
    def _known_sources(cls, value: str) -> str:
        """Refuses an unknown source name at startup (#536)."""
        parse_sources(value)
        return value

    @field_validator("SCAN_PHOTO_READER")
    @classmethod
    def _known_photo_reader(cls, value: str) -> str:
        """Refuses a photo reader other than ``tesseract`` or ``surya`` at
        startup (#561)."""
        if value not in ("tesseract", "surya"):
            raise ValueError("SCAN_PHOTO_READER must be tesseract or surya")
        return value

    @property
    def keton_sources(self) -> frozenset[MenuSourceName]:
        """``KETON_SOURCES`` parsed: the sources Keton answers (#536)."""
        return parse_sources(self.KETON_SOURCES)

    @property
    def prediction_log_configured(self) -> bool:
        """True when ``PREDICTION_LOG_ENABLED`` is set: Keton's prediction
        log is on (#535, D47). It writes only while ``CLASSIFIER_ENGINE`` is
        ``keton``."""
        return self.PREDICTION_LOG_ENABLED

    @field_validator("PREDICTION_LOG_SKIP_SOURCES")
    @classmethod
    def _known_skipped_sources(cls, value: str) -> str:
        """Refuses an unknown source name at startup (#535)."""
        parse_sources(value, "PREDICTION_LOG_SKIP_SOURCES")
        return value

    @property
    def prediction_log_skip_sources(self) -> frozenset[MenuSourceName]:
        """``PREDICTION_LOG_SKIP_SOURCES`` parsed: the sources whose
        predictions are never logged (#535)."""
        return parse_sources(
            self.PREDICTION_LOG_SKIP_SOURCES, "PREDICTION_LOG_SKIP_SOURCES"
        )


@lru_cache
def get_settings() -> Settings:
    """Return the cached Settings singleton.

    Using lru_cache means environment variables are read once at startup.
    Tests override this via ``app.dependency_overrides``.
    """
    return Settings()
