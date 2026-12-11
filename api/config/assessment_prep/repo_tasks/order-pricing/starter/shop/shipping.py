"""Shipping charges."""

from __future__ import annotations

from decimal import Decimal

from shop.money import ZERO

FREE_SHIPPING_THRESHOLD = Decimal("50.00")

SHIPPING_RATES: dict[str, Decimal] = {
    "standard": Decimal("5.99"),
    "express": Decimal("14.99"),
}


def qualifies_for_free_shipping(amount: Decimal) -> bool:
    """Whether an order of ``amount`` ships free (standard shipping only)."""
    return amount >= FREE_SHIPPING_THRESHOLD


def shipping_cost(amount: Decimal, method: str = "standard") -> Decimal:
    """The shipping charge for an order of ``amount`` using ``method``."""
    try:
        rate = SHIPPING_RATES[method]
    except KeyError:
        raise ValueError(f"unknown shipping method {method!r}") from None
    if method == "standard" and qualifies_for_free_shipping(amount):
        return ZERO
    return rate
