"""Pydantic request and response schemas."""

import base64
import binascii
from datetime import datetime
from typing import Annotated, Any, Final, Literal, get_args

from pydantic import (
    BaseModel,
    ConfigDict,
    Field,
    PrivateAttr,
    StrictInt,
    StringConstraints,
    field_validator,
    model_validator,
)

from app.keto.models import (
    AnalysisOptionsSnapshot,
    Menu,
    MenuAnalysed,
    WireModel,
)
from app.keto.vocabulary import vocabulary
from app.store.base import PLACE_KEY_PREFIX


class HealthResponse(BaseModel):
    """Response body for ``GET /v1/health``."""

    status: str
    version: str
    model_configured: bool
    """True only when ``CLASSIFIER_ENGINE`` is ``keton`` and a Keton bundle
    is loaded (#527)."""
    model_version: str | None
    """The loaded Keton bundle's card version when ``model_configured``,
    else ``None``. Never a path."""
    photo_reader: Literal["tesseract", "surya"] = "tesseract"
    """``SCAN_PHOTO_READER`` (#564). Sent only when it is ``surya``: a body
    without it means Tesseract, as every body before #564 did."""
    surya_server_answers: bool | None = None
    """Whether the Surya server answered its health check just now; sent
    only with ``photo_reader: "surya"``. Never its URL."""


class ErrorResponse(BaseModel):
    """Body of every error the backend itself originates: ``{reason,
    status_code}``. A scan that gave no dish because a photo was too small
    (``tooSmall``, #588) also names the pages, from 1, as ``tooSmallPages``
    and ``unreadPages``, each written only when not empty, so every other
    error keeps exactly its two keys."""

    reason: str
    status_code: int
    too_small_pages: list[int] | None = Field(
        default=None, serialization_alias="tooSmallPages"
    )
    unread_pages: list[int] | None = Field(
        default=None, serialization_alias="unreadPages"
    )


ImageMimeType = Literal["image/jpeg", "image/png", "image/webp", "application/pdf"]


def _strict_base64(value: str) -> str:
    """``value`` unchanged when it is strict, padded standard base64.

    Used by ``ScanPage``. The message is fixed: the
    default one would not quote the value, but nothing about a page's bytes
    belongs in an error either.
    """
    try:
        base64.b64decode(value, validate=True)
    except (binascii.Error, ValueError):
        raise ValueError("data must be standard base64") from None
    return value


def _base64_decoded_size(data: str) -> int:
    """The decoded length of base64 ``_strict_base64`` accepted.

    Exact for such input: every 4 characters are 3 bytes, less one per
    ``=`` of padding.
    """
    padding = len(data) - len(data.rstrip("="))
    return len(data) * 3 // 4 - padding


class WebsiteFetchRequest(BaseModel):
    """Request body for ``POST /v1/website/fetch`` (D19, #181).

    The URL travels in the body, not the query string, so the per-request
    log line (which records the route path) never carries it.
    """

    url: str = Field(..., min_length=1, max_length=2048)


class WebsiteFetchResponse(BaseModel):
    """A successful ``POST /v1/website/fetch``: one HTML page or PDF.

    ``body`` is the decoded page text for ``html`` and standard base64 for
    ``pdf``. ``final_url`` is the URL after redirects, so the app resolves
    the page's relative links against the right base.
    """

    kind: Literal["html", "pdf"]
    content_type: str
    body: str
    final_url: str


MenuStoreSource = Literal["scan", "website"]
"""Where a stored menu came from: the Dart ``MenuSource`` names (#310),
less the platforms whose menus are never stored: ``wolt`` and ``tenbis``
(D39), ``tabit`` and ``ontopo`` (#603)."""

MENU_STORE_SOURCES: Final[frozenset[str]] = frozenset(get_args(MenuStoreSource))

MENU_STORE_MAX_PLATFORM_ID: Final = 512

PlatformId = Annotated[
    str,
    StringConstraints(
        strip_whitespace=True, min_length=1, max_length=MENU_STORE_MAX_PLATFORM_ID
    ),
]


ISRAEL_MIN_LATITUDE: Final = 29.4
ISRAEL_MAX_LATITUDE: Final = 33.4
ISRAEL_MIN_LONGITUDE: Final = 34.2
ISRAEL_MAX_LONGITUDE: Final = 35.9
"""The box an uploaded restaurant's coordinates must fall in (#652): the same
box as the street search's ``app.services.places.ISRAEL_BBOX``, a test pins
them equal. A sanity check, not a border: it refuses a swapped pair (a
longitude of 32 is in the sea off Libya), a zero pair and any place outside
the country the app serves, and admits a sliver of the neighbours, which the
place search the client picks from (#650, #651) never answers anyway."""

Latitude = Annotated[
    float,
    Field(ge=ISRAEL_MIN_LATITUDE, le=ISRAEL_MAX_LATITUDE, allow_inf_nan=False),
]
Longitude = Annotated[
    float,
    Field(ge=ISRAEL_MIN_LONGITUDE, le=ISRAEL_MAX_LONGITUDE, allow_inf_nan=False),
]


UploadOrigin = Literal["scan", "paste", "pdf", "website"]
"""The pin sources an upload may name (D47): every
``app.store.base.PinSource`` but ``seed``."""

_ORIGINS: Final[dict[str, frozenset[str]]] = {
    "scan": frozenset({"scan", "paste", "pdf"}),
    "website": frozenset({"website", "pdf"}),
}


class MenuUploadRequest(BaseModel):
    """Request body for ``POST /v1/menus`` (#310): one menu a user opened.

    ``(source, platform_id)`` names the venue's menu on its platform (a Wolt
    slug, a 10bis restaurant id, a scan's or website's own key) and is the
    stored row's whole identity. Nothing in the body names the sender, and
    the install id the route requires never reaches the store.

    ``menu`` is the client's normalised menu and ``analysis`` its optional
    analysis, each read as the Dart wire model (``Menu.toJson``,
    ``MenuAnalysed.toJson``) and refused when malformed (#688). The menu
    must be this venue's: its ``venueRef`` source is ``source``, and its
    ``platformId`` is ``platform_id``, or, when the body names a place,
    ``platform_id`` is that place's key (``place/<place_id>``, #651). It
    must list at least one dish, and the analysis may only place dishes the
    menu lists. The backend reads no score out of the analysis. A null
    ``venue_name``, ``city`` or ``analysis`` never erases what an earlier
    upload stored.

    ``latitude``/``longitude``, ``address`` and ``place_id`` (#652) name the
    restaurant's place, as the client picked it (#651): the restaurant's
    coordinates, never the device's. The pair comes together or not at all
    and must lie in the Israel box above. Like the name, a null never
    erases a stored value. Without coordinates a menu is stored as before
    and never appears on the map.

    ``origin`` (D47) says more precisely where the menu came from, for its
    pin on the map: ``paste`` or ``pdf`` for a ``scan``, ``pdf`` for a
    ``website``. Null (an app that does not send it) shows ``source``.
    ``seed``, KetoClub's own script's mark (D49), is never accepted here:
    no upload can claim it.
    """

    source: MenuStoreSource
    platform_id: PlatformId
    venue_name: str | None = Field(default=None, max_length=200)
    city: str | None = Field(default=None, max_length=200)
    menu: Menu
    analysis: MenuAnalysed | None = None
    latitude: Latitude | None = None
    longitude: Longitude | None = None
    address: str | None = Field(default=None, max_length=300)
    place_id: str | None = Field(default=None, max_length=200)
    origin: UploadOrigin | None = None

    @model_validator(mode="after")
    def _coordinates_come_in_pairs(self) -> "MenuUploadRequest":
        if (self.latitude is None) != (self.longitude is None):
            raise ValueError("latitude and longitude come together or not at all")
        return self

    @model_validator(mode="after")
    def _origin_fits_the_source(self) -> "MenuUploadRequest":
        if self.origin is not None and self.origin not in _ORIGINS[self.source]:
            raise ValueError(f"origin {self.origin} is not a {self.source} origin")
        return self

    @model_validator(mode="after")
    def _menu_matches_the_key(self) -> "MenuUploadRequest":
        ref = self.menu.venue_ref
        keys = {ref.platform_id}
        if self.place_id is not None:
            keys.add(f"{PLACE_KEY_PREFIX}{self.place_id}")
        if ref.source != self.source or self.platform_id not in keys:
            raise ValueError("menu.venueRef must be source/platform_id")
        dish_ids = {dish.id for dish in self.menu.all_dishes()}
        if not dish_ids:
            raise ValueError("menu must list at least one dish")
        if self.analysis is not None and any(
            dish.dish_id not in dish_ids for dish in self.analysis.dishes
        ):
            raise ValueError("analysis places a dish the menu does not list")
        return self


class MenuStoredResponse(BaseModel):
    """A successful ``POST /v1/menus``: 201 when the row is new, 200 when
    refreshed, 202 when it waits in the review queue (D62)."""

    created: bool
    submission_count: int
    queued: bool = False
    """True when the upload would replace the menu of a restaurant on the
    map and waits for the owner (D62): nothing changed on the map."""


class StoredMenuResponse(BaseModel):
    """Response body for ``GET /v1/menus/{source}/{platform_id}`` (#310).

    Timestamps are UTC (stored naive, as every table here stores them).
    """

    source: MenuStoreSource
    platform_id: str
    venue_name: str | None
    city: str | None
    menu: dict[str, Any]
    analysis: dict[str, Any] | None
    dish_count: int
    score: float | None
    first_seen_at: datetime
    last_seen_at: datetime
    submission_count: int


# --- #652: the map's restaurants ----------------------------------------------

RESTAURANTS_DEFAULT_LIMIT: Final = 100
RESTAURANTS_MAX_LIMIT: Final = 200
RESTAURANTS_MAX_OFFSET: Final = 2000
"""How far ``GET /v1/restaurants`` pages: a map that needs more than 2,200
pins in one box should zoom in, and a deeper page would only scan more
rows."""

VerdictFilter = Literal["orderAsIs", "modifiable"]
"""``GET /v1/restaurants?verdict=``: a restaurant with at least one *food*
dish of that verdict (``nonKeto`` is not a filter: nobody looks for one)."""


class RestaurantCounts(BaseModel):
    """A restaurant's food-only verdict counts (D21): ``VerdictCounts``."""

    green: int
    yellow: int
    hidden_carb_yellow: int
    red: int


class RestaurantSummary(BaseModel):
    """One restaurant on the map: a stored menu that has coordinates.

    ``score`` and ``counts`` are the server's own food-only reduction of the
    stored analysis (D21), null together when there is no analysis this
    server can read. ``name`` is the stored ``venue_name``. No field names
    who uploaded it.
    """

    source: MenuStoreSource
    platform_id: str
    name: str | None
    city: str | None
    address: str | None
    place_id: str | None
    latitude: float
    longitude: float
    score: float | None
    counts: RestaurantCounts | None
    dish_count: int
    last_seen_at: datetime
    fit: dict[str, Any] | None = None


class RestaurantsResponse(BaseModel):
    """A successful ``GET /v1/restaurants``: one page, best score first.
    ``next_offset`` is the ``offset`` of the next page, null on the last."""

    restaurants: list[RestaurantSummary]
    next_offset: int | None


class RestaurantResponse(RestaurantSummary):
    """A successful ``GET /v1/restaurants/{source}/{platform_id}``: the
    summary, the stored menu and the analysis the counts were read from."""

    menu: dict[str, Any]
    analysis: dict[str, Any] | None
    first_seen_at: datetime
    submission_count: int


# --- D25: complete results (#321) ---------------------------------------------
#
# Every model below is camelCase on the wire (``WireModel``), unlike the
# snake_case bodies above: they carry the Dart ``Menu``/``MenuAnalysed``
# JSON (``app.keto.models``) and are read by the same Dart ``tryFrom`` code,
# so one casing runs through each body. Routes are added by #333 (classify,
# text-menu) and #334 (scan, website-menu); ``backend_plan.md`` §3.3 is the
# route contract.

MAX_DIETARY_CONSTRAINTS: Final = 3
"""As many constraints as the app has "Your keto rules" toggles (#56)."""

MAX_DIETARY_CONSTRAINT_CHARS: Final = 1000

MAX_SCAN_PAGES: Final = 6
"""The schema's hard bound; ``SCAN_MAX_PAGES`` may only lower it."""

MAX_TEXT_MENU_CHARS: Final = 100_000

DietaryConstraint = Annotated[
    str, Field(min_length=1, max_length=MAX_DIETARY_CONSTRAINT_CHARS)
]


def known_dietary_constraints() -> frozenset[str]:
    """The three Dart dietary constraints a ``dietaryConstraints`` item may
    be (``seedOilFreeConstraint``, ``dairyFreeConstraint``,
    ``carnivoreOnlyConstraint``), verbatim from the shared vocabulary."""
    dietary = vocabulary().dietary
    return frozenset(
        {
            dietary.seed_oil_free_constraint,
            dietary.dairy_free_constraint,
            dietary.carnivore_only_constraint,
        }
    )


class ClassificationOptionsBody(WireModel):
    """The options one analysis is made under: ``{netCarbLimitGrams,
    dietaryConstraints}``, the Dart ``AnalysisOptionsSnapshot`` with bounds.

    ``dietaryConstraints`` holds the constraint texts themselves, exactly as
    the Dart ``ClassificationOptions.dietaryConstraints`` holds them
    (``seedOilFreeConstraint`` and its two siblings), so the server can
    echo them back as the result's ``options`` snapshot byte for byte and the
    client's ``_reusableAnalysis`` accepts it. **Any item that is not one of
    those known constraints is refused** (422, by ``_known_constraints_only``),
    as is one given twice: free text here would otherwise be stored and
    echoed back.
    """

    net_carb_limit_grams: Annotated[StrictInt, Field(ge=1, le=50)]
    dietary_constraints: list[DietaryConstraint] = Field(
        default_factory=list, max_length=MAX_DIETARY_CONSTRAINTS
    )

    @field_validator("dietary_constraints")
    @classmethod
    def _known_constraints_only(cls, value: list[str]) -> list[str]:
        # The message names the rule, never the value: free text sent here
        # is exactly what must not travel any further, a log line included.
        known = known_dietary_constraints()
        if any(item not in known for item in value):
            raise ValueError("each dietary constraint must be a known constraint")
        if len(set(value)) != len(value):
            raise ValueError("a dietary constraint may be given only once")
        return value

    def snapshot(self) -> AnalysisOptionsSnapshot:
        """These options as the snapshot a returned analysis records."""
        return AnalysisOptionsSnapshot(
            net_carb_limit_grams=self.net_carb_limit_grams,
            dietary_constraints=list(self.dietary_constraints),
        )


def _is_none(value: object) -> bool:
    """Whether an optional field is unset, so it is left out of the JSON."""
    return value is None


class ScanImprovementTicket(WireModel):
    """``improvement`` on an answer (#567, D36, D38): the id of a background job
    to poll at ``GET /v1/scan/improvements/{id}``.

    On ``POST /v1/scan`` it may be a job reading the same pages again
    (#567), with no ``kind``. On any route that answers a Keton analysis
    whose dishes past ``KETON_MAX_DISHES`` took the rule engine's verdict,
    it is the second pass judging them (D38), with ``kind`` ``"dishes"``:
    the app then says it is checking the rest of the dishes, not reading
    photos again."""

    id: str
    state: Literal["queued"] = "queued"
    kind: Literal["dishes"] | None = Field(default=None, exclude_if=_is_none)

    @classmethod
    def for_dishes(cls, job_id: str | None) -> "ScanImprovementTicket | None":
        """The ticket of a second-pass job ``job_id``, or ``None``."""
        return None if job_id is None else cls(id=job_id, kind="dishes")


class ClassifyRequest(WireModel):
    """``POST /v1/classify``: a menu the client already holds, to analyse."""

    menu: Menu
    options: ClassificationOptionsBody


class ClassifyResponse(WireModel):
    """A successful ``POST /v1/classify``. ``improvement``, left out when
    there is none, is the second pass over dishes past
    ``KETON_MAX_DISHES`` (D38)."""

    analysis: MenuAnalysed
    improvement: ScanImprovementTicket | None = Field(default=None, exclude_if=_is_none)


class FactsRequest(WireModel):
    """``POST /v1/facts``: a menu the client already holds, to read (D64)."""

    menu: Menu
    provider: Annotated[str, Field(max_length=40)] | None = None
    """The company the app's privacy text names as the one that reads the
    dishes (#812); nothing is read unless it is the one that would."""


class MenuFactsBody(WireModel):
    """A menu's dish facts (D64). :attr:`dishes` and :attr:`unread` together
    are exactly the menu's dishes."""

    schema_version: int
    """The version of ``app/facts/dish_facts.schema.json`` the records are
    written in."""
    model: str
    """The extractor that read them: a name of the server's price table."""
    dishes: dict[str, dict[str, Any]]
    """One record a dish id, in that schema's own snake_case."""
    unread: list[str]
    """The dishes with no valid record, in menu order."""


class FactsResponse(WireModel):
    """A successful ``POST /v1/facts``."""

    facts: MenuFactsBody


class ScanPage(WireModel):
    """One page on ``POST /v1/scan``: ``{mimeType, data}``.

    One of four page types (JPEG, PNG, WebP, PDF), and strict, padded
    standard base64, decoded once here so the route can check its size.
    """

    mime_type: ImageMimeType
    data: str = Field(..., min_length=1)
    _decoded_size: int = PrivateAttr(default=0)

    @field_validator("data")
    @classmethod
    def _data_is_base64(cls, value: str) -> str:
        return _strict_base64(value)

    @model_validator(mode="after")
    def _record_decoded_size(self) -> "ScanPage":
        self._decoded_size = _base64_decoded_size(self.data)
        return self

    @property
    def decoded_size(self) -> int:
        """The page's size in bytes once decoded."""
        return self._decoded_size

    def content(self) -> bytes:
        """The page's bytes. The reader goes by what they are, not by
        ``mime_type`` (D33)."""
        return base64.b64decode(self.data, validate=True)


class ScanRequest(WireModel):
    """``POST /v1/scan``: one to ``MAX_SCAN_PAGES`` photographed or PDF
    pages of one menu (D15), read with no tokens (D33, #506)."""

    pages: list[ScanPage] = Field(..., min_length=1, max_length=MAX_SCAN_PAGES)
    options: ClassificationOptionsBody

    def page_bound_violation(self, max_pages: int, max_bytes: int) -> str | None:
        """Why ``pages`` breaks the configured bounds, or None when it does not.

        More than ``max_pages`` pages, or any page over ``max_bytes`` once
        decoded. The message names the bound, never a page's content.
        """
        if len(self.pages) > max_pages:
            return f"at most {max_pages} pages per request"
        for index, page in enumerate(self.pages):
            if page.decoded_size > max_bytes:
                return f"page {index} is over {max_bytes} bytes once decoded"
        return None


class ScannedMenuResponse(WireModel):
    """A successful ``POST /v1/scan`` or ``POST /v1/text-menu``: the menu
    read from the user's pages or text (``venueRef.source`` is ``scan``) and
    its analysis, which is never null on these routes.

    The fields after ``analysis`` are optional and additive: each is
    written only when set, so an older app reads the same body it always
    did. ``tooSmallPages`` (#565) names the scan pages, from 1, whose
    photograph was too small to read well (:mod:`app.reading.readable`);
    ``unreadPages`` the pages nothing was read from (a failed or timed-out
    reading, an undecodable picture, no Tesseract, past the OCR cap).
    """

    menu: Menu
    analysis: MenuAnalysed
    too_small_pages: list[int] | None = Field(default=None, exclude_if=_is_none)
    unread_pages: list[int] | None = Field(default=None, exclude_if=_is_none)


class ScanResponse(ScannedMenuResponse):
    """A successful ``POST /v1/scan`` or ``POST /v1/text-menu``:
    :class:`ScannedMenuResponse`, and ``improvement`` when a background job
    was queued (#567, D36, D38). The key is left out, not null, when there is
    none, so an older app sees the answer it always did."""

    improvement: ScanImprovementTicket | None = Field(default=None, exclude_if=_is_none)


ImprovementState = Literal["queued", "running", "done", "failed"]
"""Where a scan improvement job is (#567)."""


class ScanImprovementStatus(WireModel):
    """``GET /v1/scan/improvements/{id}`` (#567): ``{state, pagesDone,
    pagesTotal}``; when ``state`` is ``done`` also ``keptFirst``, and when
    that is false ``result``, the menu and analysis in ``POST /v1/scan``'s
    shape. A key that does not apply is left out, not null."""

    state: ImprovementState
    pages_done: int
    pages_total: int
    kept_first: bool | None = Field(default=None, exclude_if=_is_none)
    result: ScannedMenuResponse | None = Field(default=None, exclude_if=_is_none)


class TextMenuRequest(WireModel):
    """``POST /v1/text-menu``: a menu pasted as text (D18)."""

    text: str = Field(..., min_length=1, max_length=MAX_TEXT_MENU_CHARS)
    options: ClassificationOptionsBody


class WebsiteMenuRequest(WireModel):
    """``POST /v1/website-menu``: a restaurant's own site (D19).

    The URL is in the body, as on ``/v1/website/fetch``, so the request log
    (which records the path) never carries it.
    """

    url: str = Field(..., min_length=1, max_length=2048)
    options: ClassificationOptionsBody


class WebsiteMenuResponse(WireModel):
    """A successful ``POST /v1/website-menu``. ``analysis`` is null only when
    the menu found has no dish to classify. ``improvement``, left out when
    there is none, is the second pass over dishes past
    ``KETON_MAX_DISHES`` (D38)."""

    menu: Menu
    analysis: MenuAnalysed | None
    improvement: ScanImprovementTicket | None = Field(default=None, exclude_if=_is_none)


class PlaceSearchRequest(BaseModel):
    """``POST /v1/places/search``: a typed street, ``{query, language?}``.

    ``query`` is trimmed before its 2..120 bounds apply and travels in the
    body, so no access-log line carries it. ``language`` picks the names
    Photon answers in: ``he`` (the default) asks for the local names.
    An unknown field is a 422, as on every other request model (#689).
    """

    model_config = ConfigDict(extra="forbid")

    query: Annotated[
        str, StringConstraints(strip_whitespace=True, min_length=2, max_length=120)
    ]
    language: Literal["he", "en"] = "he"


class PlaceResponse(BaseModel):
    """One geocoded street or address."""

    label: str
    city: str | None
    latitude: float
    longitude: float


class PlacesResponse(BaseModel):
    """A successful ``POST /v1/places/search``: at most six places, in
    Photon's order; an empty list means no match."""

    places: list[PlaceResponse]
