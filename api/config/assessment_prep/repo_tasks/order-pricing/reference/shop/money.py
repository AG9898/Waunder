"""Money helpers.

Every amount in the pricing service is a :class:`decimal.Decimal`. Floats are never used for
arithmetic; they are only accepted at the edges (JSON payloads) and converted immediately.
"""

from __future__ import annotations

from decimal import ROUND_HALF_UP, Decimal, InvalidOperation
from typing import Union

CENT = Decimal("0.01")
ZERO = Decimal("0.00")

MoneyLike = Union[Decimal, int, float, str]


def to_money(value: MoneyLike) -> Decimal:
    """Coerce a price-like input into a Decimal.

    Floats go through ``repr`` first: ``Decimal(19.99)`` would carry the binary approximation
    (19.989999999999998436805981327779591083526611328125), while ``Decimal(repr(19.99))`` is
    exactly 19.99.
    """
    if isinstance(value, bool):
        raise TypeError("booleans are not money")
    if isinstance(value, Decimal):
        return value
    if isinstance(value, float):
        value = repr(value)
    try:
        return Decimal(str(value).strip())
    except InvalidOperation as exc:
        raise ValueError(f"not a money amount: {value!r}") from exc


def round_money(amount: Decimal) -> Decimal:
    """Round an amount to whole cents, half-up (an exact half cent rounds away from zero)."""
    return amount.quantize(CENT, rounding=ROUND_HALF_UP)


def percent_of(amount: Decimal, percent: Decimal) -> Decimal:
    """Return ``percent`` percent of ``amount``, unrounded."""
    return amount * percent / Decimal(100)


def format_money(amount: Decimal) -> str:
    """Render an amount for display, e.g. ``$1,234.50``."""
    return f"${round_money(amount):,.2f}"
