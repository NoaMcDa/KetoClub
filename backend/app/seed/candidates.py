"""The restaurants the seed reads, and which of their websites it may read
(D49, #674). Pure: no I/O, nothing raises on odd data.

A :class:`Candidate` is one restaurant, café or fast-food place that names a
website, from OpenStreetMap (an Overpass ``out center tags`` reply) or from
Overture Maps' places (the GeoJSON the official ``overturemaps`` command
writes), or from a hand-made sources file (:func:`from_sources`, each row
with its menu's address). Its ``id`` is the place id the app's "Which
restaurant is this?" step uses (D46): ``osm:<type>/<number>`` for an
OpenStreetMap place, so a seeded pin and a user's naming of the same place
share one stored row, and ``overture:<GERS id>`` for a place only Overture
lists.

**Only a restaurant's own website is read.** :func:`website_skip_reason`
refuses, before anything is fetched, a website on Wolt, 10bis, Tabit or
Ontopo (the golden ``website.platformHosts``, D39, #603: no platform data is
read or stored, #649) and a website that is not the restaurant's own: a
social profile, a listing or ordering site, a map or a link shortener.
"""

import math
import unicodedata
from collections.abc import Iterable, Mapping, Sequence
from dataclasses import dataclass, field, replace
from typing import Any, Final
from urllib.parse import urlsplit

import regex

from app.keto.vocabulary import vocabulary
from app.website.ref import normalise_website_url

PLATFORM_WEBSITE: Final = "platformWebsite"
"""The website is on Wolt, 10bis, Tabit or Ontopo: never read (D39, #649)."""

NOT_OWN_WEBSITE: Final = "notOwnWebsite"
"""The website is a social profile, a listing, ordering or map site, or a
short link: not the restaurant's own, so not read."""

NO_WEBSITE: Final = "noWebsite"
"""The website tag holds nothing that reads as a public web address."""

EXTRA_PLATFORM_HOSTS: Final[tuple[str, ...]] = ("tbit.be",)
"""Hosts of the D39 platforms the golden list does not name: Tabit's short
links. Treated exactly like ``website.platformHosts``."""

NOT_OWN_HOSTS: Final[tuple[str, ...]] = (
    # Social profiles and link pages.
    "facebook.com",
    "fb.com",
    "fb.me",
    "instagram.com",
    "tiktok.com",
    "twitter.com",
    "x.com",
    "youtube.com",
    "linktr.ee",
    "wa.me",
    "whatsapp.com",
    "t.me",
    # Maps.
    "google.com",
    "goo.gl",
    "g.page",
    "waze.com",
    # Short links: where they lead is unknown until followed.
    "bit.ly",
    "tinyurl.com",
    "did.li",
    # Listing, review and ordering sites.
    "rest.co.il",
    "rol.co.il",
    "2eat.co.il",
    "easy.co.il",
    "eshkol-info.co.il",
    "igod.co.il",
    "mouse.co.il",
    "zap.co.il",
    "d.co.il",
    "b144.co.il",
    "tripadvisor.com",
    "tripadvisor.co.il",
    "yelp.com",
    "foursquare.com",
    "mishloha.co.il",
    "mishlohim.co.il",
    "cibus.co.il",
    "booking.com",
)
"""Hosts (and their subdomains) that are not a restaurant's own website.
Measured on Overture's Tel Aviv places of 2026-11-18: these were most of
the websites that were not a restaurant's own."""

DUPLICATE_DISTANCE_METRES: Final = 75.0
"""Two places this close with the same name are one restaurant."""

_NOT_LETTER_OR_DIGIT: Final = regex.compile(r"[^\p{L}\p{N}]+")
_MARKS: Final = regex.compile(r"\p{M}+")
_EARTH_RADIUS_METRES: Final = 6_371_000.0


@dataclass(frozen=True, slots=True)
class Candidate:
    """One restaurant the seed may read.

    ``website`` is the address as the source gave it (with ``https://``
    added when it had no scheme); ``skip_reason`` is set when the seed will
    not read it (:func:`website_skip_reason`). ``osm_id`` and
    ``overture_id`` are the source ids; a place both list keeps both.
    """

    id: str
    name: str
    latitude: float
    longitude: float
    website: str
    address: str | None = None
    city: str | None = None
    osm_id: str | None = None
    overture_id: str | None = None
    skip_reason: str | None = field(default=None)

    def to_json(self) -> dict[str, Any]:
        """The candidate as ``candidates.json`` stores it."""
        return {
            "id": self.id,
            "name": self.name,
            "latitude": self.latitude,
            "longitude": self.longitude,
            "website": self.website,
            "address": self.address,
            "city": self.city,
            "osm_id": self.osm_id,
            "overture_id": self.overture_id,
            "skip_reason": self.skip_reason,
        }

    @classmethod
    def from_json(cls, raw: Mapping[str, Any]) -> "Candidate":
        """A candidate :meth:`to_json` wrote."""
        return cls(
            id=str(raw["id"]),
            name=str(raw["name"]),
            latitude=float(raw["latitude"]),
            longitude=float(raw["longitude"]),
            website=str(raw["website"]),
            address=_text(raw.get("address")),
            city=_text(raw.get("city")),
            osm_id=_text(raw.get("osm_id")),
            overture_id=_text(raw.get("overture_id")),
            skip_reason=_text(raw.get("skip_reason")),
        )

    @property
    def website_key(self) -> str | None:
        """The website as the reader addresses it (the ``website/<url>``
        ref's url), or None when it is no public web address. Two
        candidates with one key are read once."""
        return normalise_website_url(self.website)


def _text(value: object) -> str | None:
    if not isinstance(value, str):
        return None
    stripped = value.strip()
    return stripped or None


def _with_scheme(raw: str) -> str:
    """``raw`` trimmed, with ``https://`` in front when it names no scheme
    (OpenStreetMap often holds ``www.example.co.il``)."""
    text = raw.strip()
    if "://" not in text:
        return f"https://{text}"
    return text


def _host_matches(host: str, hosts: Iterable[str]) -> bool:
    return any(host == known or host.endswith(f".{known}") for known in hosts)


def host_skip_reason(host: str) -> str | None:
    """Why a website on ``host`` is never read, or None when it may be:
    :data:`PLATFORM_WEBSITE` for a platform's host or subdomain,
    :data:`NOT_OWN_WEBSITE` for one of :data:`NOT_OWN_HOSTS`. A lookalike
    (``notwolt.com``) is not a platform."""
    clean = host.strip().lower().rstrip(".")
    platforms = (*vocabulary().website.platform_hosts, *EXTRA_PLATFORM_HOSTS)
    if _host_matches(clean, platforms):
        return PLATFORM_WEBSITE
    if _host_matches(clean, NOT_OWN_HOSTS):
        return NOT_OWN_WEBSITE
    return None


def website_skip_reason(website: str) -> str | None:
    """Why ``website`` is not read, or None when it is a restaurant's own
    public website."""
    normalised = normalise_website_url(website)
    if normalised is None:
        return NO_WEBSITE
    return host_skip_reason(urlsplit(normalised).hostname or "")


def _checked(candidate: Candidate) -> Candidate:
    return replace(candidate, skip_reason=website_skip_reason(candidate.website))


# --- OpenStreetMap ----------------------------------------------------------

OSM_AMENITIES: Final = frozenset({"restaurant", "cafe", "fast_food"})


def _osm_website(tags: Mapping[str, Any]) -> str | None:
    for key in ("website", "contact:website"):
        value = _text(tags.get(key))
        if value is not None:
            # OpenStreetMap separates several values with ";": the first.
            first = _text(value.split(";")[0])
            if first is not None:
                return _with_scheme(first)
    return None


def _osm_address(tags: Mapping[str, Any]) -> str | None:
    street = _text(tags.get("addr:street"))
    number = _text(tags.get("addr:housenumber"))
    city = _text(tags.get("addr:city"))
    line = " ".join(part for part in (street, number) if part)
    parts = [part for part in (line, city) if part]
    return ", ".join(parts) or None


def _osm_name(tags: Mapping[str, Any]) -> str | None:
    return _text(tags.get("name")) or _text(tags.get("name:he"))


def from_overpass(reply: Mapping[str, Any]) -> list[Candidate]:
    """Every restaurant, café and fast-food place in an Overpass JSON reply
    (``out center tags``) that has a name, a position and a website.

    A node's position is its own; a way's or relation's is its ``center``.
    """
    candidates: list[Candidate] = []
    elements = reply.get("elements")
    if not isinstance(elements, list):
        return candidates
    for element in elements:
        if not isinstance(element, dict):
            continue
        tags = element.get("tags")
        kind = element.get("type")
        number = element.get("id")
        if not isinstance(tags, dict) or kind not in ("node", "way", "relation"):
            continue
        if isinstance(number, bool) or not isinstance(number, int):
            continue
        if tags.get("amenity") not in OSM_AMENITIES:
            continue
        position = element if kind == "node" else element.get("center")
        if not isinstance(position, dict):
            continue
        latitude, longitude = position.get("lat"), position.get("lon")
        name, website = _osm_name(tags), _osm_website(tags)
        if not _is_coordinate(latitude, longitude) or not name or not website:
            continue
        assert isinstance(latitude, int | float)
        assert isinstance(longitude, int | float)
        osm_id = f"osm:{kind}/{number}"
        candidates.append(
            _checked(
                Candidate(
                    id=osm_id,
                    name=name,
                    latitude=float(latitude),
                    longitude=float(longitude),
                    website=website,
                    address=_osm_address(tags),
                    city=_text(tags.get("addr:city")),
                    osm_id=osm_id,
                )
            )
        )
    return candidates


def _is_coordinate(latitude: object, longitude: object) -> bool:
    for value, limit in ((latitude, 90.0), (longitude, 180.0)):
        if isinstance(value, bool) or not isinstance(value, int | float):
            return False
        if not math.isfinite(value) or abs(value) > limit:
            return False
    return True


# --- Overture Maps ----------------------------------------------------------

OVERTURE_FOOD_ROOT: Final = "food_and_drink"
"""The root of Overture's place taxonomy that holds restaurants, cafés,
casual eateries and bars (``taxonomy.hierarchy[0]``, release 2026-11-18.0;
the older ``categories`` field and its ``eat_and_drink`` root are gone)."""

TEL_AVIV_LOCALITIES: Final = frozenset(
    {
        "תל אביב - יפו",
        "תל אביב-יפו",
        "תל אביב יפו",
        "תל אביב",
        "יפו",
        "tel aviv",
        "tel aviv-yafo",
        "tel aviv - yafo",
        "tel aviv-jaffa",
        "tel aviv yafo",
        "tel-aviv",
        "jaffa",
        "yafo",
    }
)
"""The ``addresses[0].locality`` spellings Overture's Tel Aviv places use
(compared lower-cased). A bounding box alone takes in Ramat Gan, Givatayim
and Bnei Brak, so a place is kept only when its locality is one of these."""


def _overture_address(properties: Mapping[str, Any]) -> tuple[str | None, str | None]:
    addresses = properties.get("addresses")
    if not isinstance(addresses, list) or not addresses:
        return None, None
    first = addresses[0]
    if not isinstance(first, dict):
        return None, None
    freeform, locality = _text(first.get("freeform")), _text(first.get("locality"))
    address = ", ".join(part for part in (freeform, locality) if part) or None
    return address, locality


def _overture_is_food(properties: Mapping[str, Any]) -> bool:
    taxonomy = properties.get("taxonomy")
    if not isinstance(taxonomy, dict):
        return False
    hierarchy = taxonomy.get("hierarchy")
    return (
        isinstance(hierarchy, list)
        and bool(hierarchy)
        and hierarchy[0] == OVERTURE_FOOD_ROOT
    )


def from_overture(
    collection: Mapping[str, Any],
    *,
    localities: frozenset[str] = TEL_AVIV_LOCALITIES,
    min_confidence: float = 0.5,
) -> list[Candidate]:
    """Every ``food_and_drink`` place in an Overture GeoJSON feature
    collection that is in one of ``localities``, has a name, a point and a
    website, is not marked closed, and whose ``confidence`` is at least
    ``min_confidence`` (Overture's own estimate that the place exists)."""
    candidates: list[Candidate] = []
    features = collection.get("features")
    if not isinstance(features, list):
        return candidates
    wanted = {locality.lower() for locality in localities}
    for feature in features:
        candidate = _overture_candidate(feature, wanted, min_confidence)
        if candidate is not None:
            candidates.append(_checked(candidate))
    return candidates


def _overture_candidate(
    feature: object, localities: set[str], min_confidence: float
) -> Candidate | None:
    if not isinstance(feature, dict):
        return None
    properties = feature.get("properties")
    geometry = feature.get("geometry")
    gers = _text(feature.get("id")) or (
        _text(properties.get("id")) if isinstance(properties, dict) else None
    )
    if not isinstance(properties, dict) or not isinstance(geometry, dict) or not gers:
        return None
    if geometry.get("type") != "Point" or not _overture_is_food(properties):
        return None
    status = _text(properties.get("operating_status"))
    if status is not None and status != "open":
        return None
    confidence = properties.get("confidence")
    if isinstance(confidence, int | float) and confidence < min_confidence:
        return None
    coordinates = geometry.get("coordinates")
    if not isinstance(coordinates, list) or len(coordinates) < 2:
        return None
    longitude, latitude = coordinates[0], coordinates[1]
    names = properties.get("names")
    name = _text(names.get("primary")) if isinstance(names, dict) else None
    websites = properties.get("websites")
    website = _text(websites[0]) if isinstance(websites, list) and websites else None
    address, locality = _overture_address(properties)
    if not _is_coordinate(latitude, longitude) or not name or not website:
        return None
    if locality is None or locality.lower() not in localities:
        return None
    assert isinstance(latitude, int | float)
    assert isinstance(longitude, int | float)
    overture_id = f"overture:{gers}"
    return Candidate(
        id=overture_id,
        name=name,
        latitude=float(latitude),
        longitude=float(longitude),
        website=_with_scheme(website),
        address=address,
        city=locality,
        overture_id=overture_id,
    )


# --- Deduplication ----------------------------------------------------------


def name_key(name: str) -> str:
    """``name`` as two spellings of one restaurant compare: case-folded,
    without marks (Hebrew points, accents: ``café`` is ``cafe``), every run
    of characters that are neither letters nor digits one space, trimmed."""
    decomposed = unicodedata.normalize("NFKD", name.casefold())
    bare = unicodedata.normalize("NFKC", _MARKS.sub("", decomposed))
    return _NOT_LETTER_OR_DIGIT.sub(" ", bare).strip()


def distance_metres(a: Candidate, b: Candidate) -> float:
    """The great-circle distance between two candidates, in metres."""
    lat1, lat2 = math.radians(a.latitude), math.radians(b.latitude)
    d_lat = lat2 - lat1
    d_lon = math.radians(b.longitude - a.longitude)
    h = (
        math.sin(d_lat / 2) ** 2
        + math.cos(lat1) * math.cos(lat2) * math.sin(d_lon / 2) ** 2
    )
    return 2 * _EARTH_RADIUS_METRES * math.asin(min(1.0, math.sqrt(h)))


def _same_name(a: str, b: str) -> bool:
    key_a, key_b = name_key(a), name_key(b)
    if not key_a or not key_b:
        return False
    if key_a == key_b:
        return True
    shorter, longer = sorted((key_a, key_b), key=len)
    return len(shorter) >= 4 and shorter in longer


def is_same_place(
    a: Candidate, b: Candidate, *, within: float = DUPLICATE_DISTANCE_METRES
) -> bool:
    """Whether ``a`` and ``b`` are one restaurant: closer than ``within``
    metres, and either the same name (one may contain the other, "Ruben"
    and "Ruben Rothschild") or the same website."""
    if distance_metres(a, b) >= within:
        return False
    if _same_name(a.name, b.name):
        return True
    key_a, key_b = a.website_key, b.website_key
    return key_a is not None and key_a == key_b


# --- A hand-made sources file -----------------------------------------------

PLACE_ID: Final = regex.compile(r"(?:osm:(?:node|way|relation)/[0-9]+|overture:\S+)")
"""A place id as D46 writes it: OpenStreetMap's, else Overture's."""


def from_sources(
    rows: Iterable[Mapping[str, Any]],
) -> tuple[list[Candidate], list[str]]:
    """The restaurants of a hand-made sources file (kept outside the repository),
    one per row, and a line for each row left out.

    A row is read from its ``id`` (a D46 place id, so a seeded pin and a
    user's naming of the same place share one row), ``name``, ``latitude``,
    ``longitude``, ``address`` and the address the seed reads: ``menu_url``
    (the menu's PDF or page itself), else ``website``. Every other column is
    a note for the person who keeps the list. A row with no place id, no
    name, no position or no address to read is left out; so is a second row
    with an id already listed. A website the seed never reads gets its
    ``skip_reason``, as an open-data place does.
    """
    candidates: list[Candidate] = []
    problems: list[str] = []
    seen: set[str] = set()
    for line, row in enumerate(rows, start=2):
        place_id = _text(row.get("id")) or ""
        name = _text(row.get("name"))
        latitude = _number(row.get("latitude"))
        longitude = _number(row.get("longitude"))
        read = _text(row.get("menu_url")) or _text(row.get("website"))
        if not PLACE_ID.fullmatch(place_id):
            problems.append(f"sources line {line}: no place id (osm:… or overture:…)")
        elif place_id in seen:
            problems.append(f"sources line {line}: {place_id} is listed twice")
        elif not name:
            problems.append(f"sources line {line}: no name")
        elif not _is_coordinate(latitude, longitude):
            problems.append(f"sources line {line}: no position")
        elif not read:
            problems.append(f"sources line {line}: no menu_url or website")
        else:
            assert latitude is not None and longitude is not None
            seen.add(place_id)
            osm = place_id.startswith("osm:")
            candidates.append(
                _checked(
                    Candidate(
                        id=place_id,
                        name=name,
                        latitude=latitude,
                        longitude=longitude,
                        website=_with_scheme(read),
                        address=_text(row.get("address")),
                        city=_text(row.get("city")),
                        osm_id=place_id if osm else None,
                        overture_id=None if osm else place_id,
                    )
                )
            )
    return candidates, problems


def _number(value: object) -> float | None:
    if isinstance(value, bool):
        return None
    if isinstance(value, int | float):
        return float(value)
    text = _text(value)
    if text is None:
        return None
    try:
        return float(text)
    except ValueError:
        return None


def listed_first(
    listed: Sequence[Candidate],
    found: Sequence[Candidate],
    *,
    within: float = DUPLICATE_DISTANCE_METRES,
) -> list[Candidate]:
    """The hand-listed candidates, then each candidate the open-data lists
    found that is not one of them: the same id, or :func:`is_same_place`.

    A listed restaurant keeps its own id, position and address to read (its
    menu, chosen by hand); an open-data match only fills in the source id
    it lacks.
    """
    kept = list(listed)
    rest: list[Candidate] = []
    for candidate in found:
        match = next(
            (
                index
                for index, known in enumerate(kept[: len(listed)])
                if known.id == candidate.id
                or is_same_place(known, candidate, within=within)
            ),
            None,
        )
        if match is None:
            rest.append(candidate)
            continue
        known = kept[match]
        kept[match] = replace(
            known,
            osm_id=known.osm_id or candidate.osm_id,
            overture_id=known.overture_id or candidate.overture_id,
            address=known.address or candidate.address,
            city=known.city or candidate.city,
        )
    return kept + rest


def merge(
    osm: list[Candidate],
    overture: list[Candidate],
    *,
    within: float = DUPLICATE_DISTANCE_METRES,
) -> list[Candidate]:
    """OpenStreetMap's candidates, then each Overture candidate that is not
    one of them (:func:`is_same_place`). A place both list keeps
    OpenStreetMap's id, name, position and website, with Overture's id
    beside it, Overture's address where OpenStreetMap has none, and
    Overture's website only when OpenStreetMap's is one the seed skips and
    Overture's is not."""
    merged = list(osm)
    for candidate in overture:
        match = next(
            (
                index
                for index, known in enumerate(merged[: len(osm)])
                if known.overture_id is None
                and is_same_place(known, candidate, within=within)
            ),
            None,
        )
        if match is None:
            merged.append(candidate)
            continue
        known = merged[match]
        # OpenStreetMap's website, unless only Overture's may be read.
        website_from = (
            candidate
            if known.skip_reason is not None and candidate.skip_reason is None
            else known
        )
        merged[match] = replace(
            known,
            overture_id=candidate.overture_id,
            address=known.address or candidate.address,
            city=known.city or candidate.city,
            website=website_from.website,
            skip_reason=website_from.skip_reason,
        )
    return merged
