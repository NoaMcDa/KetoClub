"""Geohash cells for the map's tiles (D47).

A geohash names a box on the map by interleaving longitude and latitude
bits, five to a base-32 character: ``sv8wr`` is a box of about 4.9 by
4.9 km around Tel Aviv, and every point inside it encodes to a string that
starts with ``sv8wr``. Five characters is a tile (``map_tiles/{cell}``),
four a cluster cell (``GET /v1/map/clusters/{cell4}``), nine what a
restaurant keeps for finer queries later.

A point on a boundary belongs to the upper box (the encoder takes the
upper half when the value equals the midpoint), so :func:`bounds` is
half-open: ``south <= latitude < north`` and ``west <= longitude < east``.

Pure: no I/O, no web code.
"""

from typing import Final

ALPHABET: Final = "0123456789bcdefghjkmnpqrstuvwxyz"
"""The geohash base-32 alphabet: the digits and the lower-case letters but
``a``, ``i``, ``l`` and ``o``."""

TILE_PRECISION: Final = 5
"""A map tile's cell: about 4.9 km by 4.9 km at the equator."""

CLUSTER_PRECISION: Final = 4
"""A cluster request's cell: 32 tiles, about 39 km by 20 km."""

POINT_PRECISION: Final = 9
"""What a restaurant document keeps: a box of a few metres."""

_INDEX: Final = {character: index for index, character in enumerate(ALPHABET)}


def encode(latitude: float, longitude: float, precision: int) -> str:
    """The geohash of ``precision`` characters of the point.

    ``latitude`` lies in -90..90 and ``longitude`` in -180..180; a value
    equal to a box's midpoint takes the upper half.
    """
    if precision < 1:
        raise ValueError("precision is at least 1")
    south, north = -90.0, 90.0
    west, east = -180.0, 180.0
    characters: list[str] = []
    bits = 0
    value = 0
    even = True
    while len(characters) < precision:
        if even:
            middle = (west + east) / 2
            if longitude >= middle:
                value = (value << 1) | 1
                west = middle
            else:
                value <<= 1
                east = middle
        else:
            middle = (south + north) / 2
            if latitude >= middle:
                value = (value << 1) | 1
                south = middle
            else:
                value <<= 1
                north = middle
        even = not even
        bits += 1
        if bits == 5:
            characters.append(ALPHABET[value])
            bits = 0
            value = 0
    return "".join(characters)


def is_cell(text: str, precision: int) -> bool:
    """Whether ``text`` is a geohash of exactly ``precision`` characters,
    in lower case."""
    return len(text) == precision and all(character in _INDEX for character in text)


def bounds(cell: str) -> tuple[float, float, float, float]:
    """``(west, south, east, north)`` of ``cell``: the half-open box its
    points fill. ``cell`` must be a valid geohash (``ValueError`` if not)."""
    south, north = -90.0, 90.0
    west, east = -180.0, 180.0
    even = True
    for character in cell:
        index = _INDEX.get(character)
        if index is None:
            raise ValueError(f"not a geohash: {cell!r}")
        for shift in range(4, -1, -1):
            bit = (index >> shift) & 1
            if even:
                middle = (west + east) / 2
                if bit:
                    west = middle
                else:
                    east = middle
            else:
                middle = (south + north) / 2
                if bit:
                    south = middle
                else:
                    north = middle
            even = not even
    return west, south, east, north


def children(cell: str) -> list[str]:
    """The 32 cells one character longer than ``cell``, in alphabet order."""
    return [cell + character for character in ALPHABET]
