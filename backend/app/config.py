"""Application configuration via pydantic-settings.

All settings are read from environment variables (and from a .env file when
present).  The .env.example file lists every variable with its default and a
short description, and a test holds the two lists equal and at most 30 long
(D74): a setting is what a deployment changes.  Any other number is a constant
beside the code that uses it.  No setting is imported at module level outside
this file; callers use the ``get_settings`` dependency.
"""

import logging
from functools import lru_cache
from typing import Annotated, Any, Literal

from pydantic import Field, SecretStr, field_validator, model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict

from app.services.admin_guard import MIN_ADMIN_TOKEN_LENGTH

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
    """Typed, validated configuration for the Komeet backend.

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
        unread = sorted(name for name in data if name not in cls.model_fields)
        if unread:
            logging.getLogger("ketoclub.config").warning(
                "settings that nothing reads, ignored; delete them from .env: %s",
                ", ".join(unread),
            )
        return data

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
    # ONNX Runtime's intra-op thread count (0 lets it use every core).
    # 1, measured by #532: right for a one-vCPU host. On a bigger host set
    # it to the cores Keton may use: 2 threads ran a menu about 1.7 times
    # as fast and 4 threads about 2.5 times.
    MODEL_THREADS: int = 1
    # Which engine analyses a text menu (#527), and Keton's kill switch
    # (#536). "off": every text menu is answered by the rule engine stamped
    # notConfigured, and no bundle is loaded at startup. "keton": the
    # analysis cache, Keton, then the rule engine, for a pasted, scanned or
    # website menu. "keton" with no bundle loaded, or for another source,
    # answers with the rule engine stamped notConfigured. Any other value
    # fails at startup.
    CLASSIFIER_ENGINE: Literal["off", "keton"] = "off"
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

    # --- Keton's prediction log (#535, D47) -----------------------------------
    # Off by default. True (with CLASSIFIER_ENGINE keton) → every fresh Keton
    # answer is written as ONE document of the store's
    # "predictions" (STORE_BACKEND: a Firestore collection, or the SQL
    # table): every dish's input, Keton's raw output and verdict, the
    # bundle version, the menu source and a time, never an install id.
    # Replaces MONGODB_URI (the owner's decision in #649, 2026-12-13: the log
    # lives in Firestore and is deleted after 90 days).
    PREDICTION_LOG_ENABLED: bool = False

    # --- Dish facts from a paid model (D64) -----------------------------------
    # POST /v1/facts: a menu's dishes read into diet-neutral facts, which the
    # app turns into verdicts for the preferences a person chose. "off" (the
    # default, and the kill switch): the route answers 503 notConfigured and
    # nothing is sent or read. "model": FACTS_MODEL reads them, for money.
    # Restaurant dish text, headings and options leave this server then; no
    # install id, address, venue or place does.
    # "photos" (D107): the photographs of POST /v1/scan go to the one model the
    # price table marks with reads_photos, to be copied, and no dish facts are
    # read. "model+photos": both. A PDF is never
    # sent. Photographs leave this server for the first time then: only with the
    # owner's yes, once the privacy text says so, and only from an app that
    # names the company first. One setting, because the server has no room for
    # another (D74) and one switch must stop everything that is paid for.
    FACTS_ENGINE: Literal["off", "model", "photos", "model+photos"] = "off"
    # The model: a "name" in app/facts_model/prices.json, which says where it
    # answers, what it costs and which environment variable holds its key.
    # Required when it reads dishes ("model", "model+photos"); an unknown name
    # fails at startup. It does not choose who copies photographs.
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
    FACTS_MONTHLY_BUDGET_USD: Annotated[float, Field(ge=0, allow_inf_nan=False)] = 7.0

    # A new menu needs an account and is counted (D97, D105): TASTE_MENUS for
    # everyone, and PASS_MENUS a period with a pass
    # (app/accounts/passes.py). False (the default): nothing is counted,
    # nobody is asked to sign in and a code opens nothing. Needs
    # FIREBASE_PROJECT_ID. True only with the owner's yes, once the privacy
    # policy says that a count is kept.
    MENU_PASS: bool = False

    # --- Scans (D15, D33, D35; #506) -------------------------------------------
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

    # --- Menu store (#310) -----------------------------------------------------
    # The server-wide cap on the store's writes (D56, #705, D74), across
    # every client: uploads to POST /v1/menus, the copy /v1/website-menu
    # keeps of the menu it read, suggestions, reports, confirmations,
    # profiles and the fresh Keton answers it keeps, in any hour and in any
    # day (both windows slide). A write that needs no account may take a
    # window to half of its cap only. 0 refuses every write. Sized to
    # Firestore's free tier of 20,000 writes a day: an upload writes 4 to 6
    # documents, so 3,300 uploads are at most 19,800 writes (D56, amended by
    # D60). Past either, a write is 429 storeRateLimited, and
    # /v1/website-menu answers without storing. At 80% of either, one warning
    # log line ("menus store writes near cap"). In memory: at most one
    # instance runs (#666), and a restart starts it again from zero (#172).
    # The operator's seed is not counted.
    MENU_STORE_WRITES_PER_HOUR: Annotated[int, Field(ge=0)] = 500
    MENU_STORE_WRITES_PER_DAY: Annotated[int, Field(ge=0)] = 3300

    # --- The map's restaurants (#652) ------------------------------------------
    # The map's background tiles (D63): what GET /v1/map/config tells the
    # app, so the provider changes without an app update. Empty (the
    # default): the route answers nulls and the app uses its own source
    # (OpenStreetMap's tiles, or the build's KETOCLUB_MAP_TILE_URL). Set:
    # an https template with {z}, {x} and {y}, and the credit the provider
    # requires, which must be set too (checked at startup). On the web the
    # new host must also be in the build's CSP (KETOCLUB_MAP_TILE_ALT_URLS).
    MAP_TILE_URL_TEMPLATE: str = ""
    MAP_TILE_ATTRIBUTION: str = ""

    # --- Accounts for contributors (D50, #658) ---------------------------------
    # The Firebase project whose ID tokens this server accepts (the token's
    # audience and issuer). Empty → every account route answers 503
    # notConfigured and firebase-admin is never imported. Deleting an
    # account also deletes its Firebase Auth user, which needs Application
    # Default Credentials allowed to manage that project's users (Cloud
    # Run's service account, docs/ACCOUNTS_SETUP.md).
    FIREBASE_PROJECT_ID: str = ""
    # The sync of a person's own history between their devices (D104, #658):
    # liked restaurants, dishes that worked or did not, usual orders and
    # notes, kept for a signed-in person who switched it on in the app. Off by
    # default, and then nothing is taken or answered; a copy already kept can
    # still be deleted. Needs FIREBASE_PROJECT_ID. The privacy text must say
    # what is kept before this is turned on.
    HISTORY_SYNC: bool = False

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

    # --- Behind a proxy -------------------------------------------------------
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
    def _passes_need_accounts(self) -> "Settings":
        """Refuses ``MENU_PASS`` with no ``FIREBASE_PROJECT_ID`` at startup
        (D105): nobody could sign in, so no new menu would ever open."""
        if self.MENU_PASS and not self.FIREBASE_PROJECT_ID.strip():
            raise ValueError("MENU_PASS=true needs FIREBASE_PROJECT_ID")
        return self

    @model_validator(mode="after")
    def _facts_need_a_model(self) -> "Settings":
        """Refuses a ``FACTS_ENGINE`` that reads dishes with no ``FACTS_MODEL``
        at startup (D64). Whether the price table has the name is checked where the
        extractor is built (``app.services.facts_extract``): the image's
        bundle stage reads these settings without that table."""
        if self.dishes_go_to_a_model and not self.FACTS_MODEL.strip():
            raise ValueError(f"FACTS_ENGINE={self.FACTS_ENGINE} needs FACTS_MODEL")
        return self

    @property
    def dishes_go_to_a_model(self) -> bool:
        """Whether ``FACTS_MODEL`` reads dishes into facts (D64)."""
        return self.FACTS_ENGINE in ("model", "model+photos")

    @property
    def photos_go_to_a_model(self) -> bool:
        """Whether a model copies a scan's photographs (D107)."""
        return self.FACTS_ENGINE in ("photos", "model+photos")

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


@lru_cache
def get_settings() -> Settings:
    """Return the cached Settings singleton.

    Using lru_cache means environment variables are read once at startup.
    Tests override this via ``app.dependency_overrides``.
    """
    return Settings()
