"""Dart runtime behaviours the platform mappers must reproduce (D25, #323).

Private to ``app.platforms``. Each helper names the Dart construct it stands
in for; Python's own spelling differs from Dart's in every one of them.
"""

import math
from typing import TypeGuard


def is_num(value: object) -> TypeGuard[int | float]:
    """Dart ``value is num``: an int or a double, never a bool."""
    return isinstance(value, (int, float)) and not isinstance(value, bool)


def dart_num_to_string(value: int | float) -> str:
    """Dart VM ``num.toString()``: ``12`` is ``"12"``, ``12.0`` is
    ``"12.0"``, and a double switches to an exponent below ``1e-6`` and from
    ``1e21`` up (Python's ``repr`` does so below ``1e-4`` and from ``1e16``).
    """
    if isinstance(value, int):
        return str(value)
    if math.isnan(value):
        return "NaN"
    if math.isinf(value):
        return "Infinity" if value > 0 else "-Infinity"
    if value == 0:
        return "-0.0" if math.copysign(1.0, value) < 0 else "0.0"
    sign = "-" if value < 0 else ""
    digits, point = _shortest_digits(abs(value))
    # The value is 0.<digits> * 10**point, so its decimal exponent is point-1.
    exp10 = point - 1
    if -6 <= exp10 < 21:
        if point <= 0:
            return f"{sign}0.{'0' * -point}{digits}"
        if point >= len(digits):
            return f"{sign}{digits}{'0' * (point - len(digits))}.0"
        return f"{sign}{digits[:point]}.{digits[point:]}"
    scientific = digits[0] + ("." + digits[1:] if len(digits) > 1 else "")
    return f"{sign}{scientific}e{'+' if exp10 >= 0 else '-'}{abs(exp10)}"


def _shortest_digits(value: float) -> tuple[str, int]:
    """``(digits, point)`` with ``value == 0.<digits> * 10**point`` using the
    shortest round-tripping digits, which ``repr`` produces."""
    text = repr(value)
    mantissa, _, exp_text = text.partition("e")
    exp10 = int(exp_text) if exp_text else 0
    whole, _, fraction = mantissa.partition(".")
    digits = whole + fraction
    point = len(whole) + exp10
    stripped = digits.lstrip("0")
    point -= len(digits) - len(stripped)
    digits = stripped.rstrip("0") or "0"
    return digits, point


def dart_string_hash(value: str) -> int:
    """Dart VM ``String.hashCode``: one-at-a-time over the UTF-16 code units,
    finalised to 30 bits.

    Unverified against a Dart VM (no golden covers it); only the 10bis
    category-id fallback for a name with no letter or digit uses it.
    """
    data = value.encode("utf-16-le", "surrogatepass")
    units = [int.from_bytes(data[i : i + 2], "little") for i in range(0, len(data), 2)]
    mask = 0xFFFFFFFF
    hash_ = 0
    for unit in units:
        hash_ = (hash_ + unit) & mask
        hash_ = (hash_ + (hash_ << 10)) & mask
        hash_ ^= hash_ >> 6
    hash_ = (hash_ + (hash_ << 3)) & mask
    hash_ ^= hash_ >> 11
    hash_ = (hash_ + (hash_ << 15)) & mask
    hash_ &= (1 << 30) - 1
    return hash_ or 1
