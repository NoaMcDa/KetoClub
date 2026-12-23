"""A typed street turned into coordinates, through Photon (#449).

Photon (https://photon.komoot.io) is an OpenStreetMap geocoder that needs no
key. The backend calls it so the provider sees this server rather than the
user's device. This module holds the upstream request and the pure mapping
from Photon's GeoJSON to ``Place`` rows; the Flutter app's direct fallback
implements the same mapping, so the rules here are exact:

- a feature is kept only when ``properties.countrycode`` is ``IL`` (any
  case), ``properties.type`` is ``house`` or ``street``, and
  ``geometry.coordinates`` is ``[longitude, latitude]`` with two finite
  numbers;
- the street is ``properties.street`` for a house and ``properties.name``
  for a street, and it must hold a letter (OSM gives some streets only a
  number, such as ``1240``, #599); a house on such a street, or on none, is
  named by its own ``properties.name`` instead, with no house number, when
  that holds a letter; any other feature without such a name is dropped;
  the house number is ``properties.housenumber`` when non-blank, for a
  house on a named street only;
- the city is ``properties.city``, else ``properties.district``, else null;
- the label is ``"<street> <housenumber>, <city>"`` with the missing parts
  left out;
- in Photon's order, a place is skipped when one already kept has the same
  label, or has the same street and house number (each trimmed and
  lowercased; a missing number matches only a missing number) and lies
  within ``DUPLICATE_DEGREES`` of it in both latitude and longitude. OSM
  often carries one address several times under different spellings of its
  city ("תל אביב", "תל אביב-יפו", "תל אביב–יפו"), and the label alone
  cannot tell those apart;
- at most ``MAX_PLACES`` are returned.

Privacy: the query, the labels and the coordinates are never logged and
never stored. httpx logs every request's URL, and Photon's URL carries the
query, so ``redact_geocoder_queries`` installs a filter that strips the
query string from httpx's line for the geocoder's host.
"""

import logging
import math
from dataclasses import dataclass
from typing import Any, Final, Literal

import httpx

# Photon's own reply is cut at this many features; the answer at MAX_PLACES.
# Asking for more than is returned leaves room for the non-Israeli, unnamed
# and duplicate features the mapping drops.
UPSTREAM_LIMIT: Final = 15
MAX_PLACES: Final = 6

# Two places with the same street and number are one address when neither
# coordinate differs by more than this (about 330 m of latitude in Israel).
DUPLICATE_DEGREES: Final = 0.003

# Israel, as minLon,minLat,maxLon,maxLat (Photon's bbox order).
ISRAEL_BBOX: Final = "34.2,29.4,35.9,33.4"

GEOCODER_HOST: Final = "photon.komoot.io"
GEOCODER_BASE_URL: Final = f"https://{GEOCODER_HOST}"
"""Photon's public instance. Never taken from a request."""

GEOCODER_USER_AGENT: Final = (
    "Komeet/1.0 (+https://github.com/NoaMcDa/KetoClub; place search)"
)
"""Names the caller and a contact address, so Photon's operators can see who
is calling."""

PLACE_SEARCHES_PER_MINUTE: Final = 60
"""How often everyone together may ask Photon in any 60 s (D74): it is a free
public service that asks for a reasonable volume."""

GEOCODER_TIMEOUT: Final = httpx.Timeout(10.0)

PlaceLanguage = Literal["he", "en"]

_KEPT_TYPES: Final = frozenset({"house", "street"})


@dataclass(frozen=True)
class MappedPlace:
    """One geocoded street or address: the route's reply fields, plus the
    street and house number the duplicate check compares."""

    label: str
    city: str | None
    latitude: float
    longitude: float
    street: str
    housenumber: str | None


def geocoder_url(base_url: str) -> str:
    """Photon's search endpoint under ``base_url``."""
    return f"{base_url.rstrip('/')}/api/"


def geocoder_params(query: str, language: PlaceLanguage) -> httpx.QueryParams:
    """The upstream query string, ``layer`` repeated.

    Photon accepts ``default``, ``de``, ``en`` and ``fr`` and refuses ``he``
    (400); ``default`` answers the local names, which in Israel are mostly
    Hebrew.
    """
    return httpx.QueryParams(
        [
            ("q", query),
            ("limit", str(UPSTREAM_LIMIT)),
            ("lang", "en" if language == "en" else "default"),
            ("bbox", ISRAEL_BBOX),
            ("layer", "house"),
            ("layer", "street"),
        ]
    )


def map_photon_places(body: Any) -> list[MappedPlace] | None:
    """The places in Photon's reply ``body``, or None when it is not the
    expected shape (not an object, or no ``features`` list).

    A feature that is not usable is skipped, never a reason to refuse the
    whole reply: Photon's results mix every kind of OSM object.
    """
    if not isinstance(body, dict):
        return None
    features = body.get("features")
    if not isinstance(features, list):
        return None

    places: list[MappedPlace] = []
    for feature in features:
        place = _map_feature(feature)
        if place is None or any(_is_duplicate(place, kept) for kept in places):
            continue
        places.append(place)
        if len(places) == MAX_PLACES:
            break
    return places


def _is_duplicate(place: MappedPlace, kept: MappedPlace) -> bool:
    """Whether ``place`` repeats ``kept``: the same label, or the same
    street and number close by."""
    if place.label == kept.label:
        return True
    return (
        _key(place.street) == _key(kept.street)
        and _key(place.housenumber) == _key(kept.housenumber)
        and abs(place.latitude - kept.latitude) <= DUPLICATE_DEGREES
        and abs(place.longitude - kept.longitude) <= DUPLICATE_DEGREES
    )


def _key(value: str | None) -> str | None:
    """``value`` trimmed and lowercased for comparison; None stays None."""
    return None if value is None else value.strip().lower()


def _map_feature(feature: Any) -> MappedPlace | None:
    if not isinstance(feature, dict):
        return None
    properties = feature.get("properties")
    geometry = feature.get("geometry")
    if not isinstance(properties, dict) or not isinstance(geometry, dict):
        return None

    country = properties.get("countrycode")
    if not isinstance(country, str) or country.upper() != "IL":
        return None
    kind = properties.get("type")
    if kind not in _KEPT_TYPES:
        return None
    position = _coordinates(geometry.get("coordinates"))
    if position is None:
        return None
    longitude, latitude = position

    if kind == "house":
        named = _name(properties.get("street"))
        # A house on a street with no name goes by its own name (#599).
        street = named or _name(properties.get("name"))
        number = _text(properties.get("housenumber")) if named else None
    else:
        street = _name(properties.get("name"))
        number = None
    if street is None:
        return None
    city = _text(properties.get("city")) or _text(properties.get("district"))

    label = street if number is None else f"{street} {number}"
    if city is not None:
        label = f"{label}, {city}"
    return MappedPlace(
        label=label.strip(),
        city=city,
        latitude=latitude,
        longitude=longitude,
        street=street,
        housenumber=number,
    )


def _text(value: Any) -> str | None:
    """``value`` trimmed, or None when it is not a non-blank string."""
    if not isinstance(value, str):
        return None
    trimmed = value.strip()
    return trimmed or None


def _name(value: Any) -> str | None:
    """``value`` as ``_text`` reads it when it holds a letter in any script,
    else None: a bare number such as ``1240`` is not a name (#599).

    ``str.isalpha`` is true for the characters of Unicode's L categories,
    the set the Flutter app's ``\\p{L}`` matches.
    """
    text = _text(value)
    if text is None or not any(ch.isalpha() for ch in text):
        return None
    return text


def _coordinates(value: Any) -> tuple[float, float] | None:
    """``[longitude, latitude]`` as two finite floats, or None."""
    if not isinstance(value, list) or len(value) != 2:
        return None
    numbers: list[float] = []
    for item in value:
        # bool is an int subclass; a true/false coordinate is not a number.
        if isinstance(item, bool) or not isinstance(item, int | float):
            return None
        number = float(item)
        if not math.isfinite(number):
            return None
        numbers.append(number)
    return numbers[0], numbers[1]


class _GeocoderQueryRedactor(logging.Filter):
    """Strips the query string from httpx's request line for the hosts it
    holds, so the typed street never reaches a log record."""

    def __init__(self) -> None:
        super().__init__()
        self.hosts: set[str] = set()

    def filter(self, record: logging.LogRecord) -> bool:
        if isinstance(record.args, tuple) and self.hosts:
            record.args = tuple(self._redact(arg) for arg in record.args)
        return True

    def _redact(self, arg: object) -> object:
        if isinstance(arg, httpx.URL) and arg.host in self.hosts and arg.query:
            return arg.copy_with(query=None)
        return arg


_REDACTOR: Final = _GeocoderQueryRedactor()
logging.getLogger("httpx").addFilter(_REDACTOR)


def redact_geocoder_queries(base_url: str) -> None:
    """Keep the query string of every request to ``base_url``'s host out of
    httpx's log line. Idempotent; called once per app."""
    host = httpx.URL(base_url).host
    if host:
        _REDACTOR.hosts.add(host)
