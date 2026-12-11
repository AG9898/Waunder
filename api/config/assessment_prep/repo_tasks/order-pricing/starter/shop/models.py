"""Domain models for checkout pricing."""

from __future__ import annotations

from dataclasses import dataclass, field
from datetime import date
from decimal import Decimal
from enum import Enum
from typing import Optional

from shop.money import ZERO


@dataclass(frozen=True)
class Product:
    """A catalog product.

    ``bulk_min_quantity``/``bulk_percent`` describe an optional line-item discount: buying at
    least ``bulk_min_quantity`` units of the product takes ``bulk_percent`` percent off that line.
    """

    sku: str
    name: str
    unit_price: Decimal
    bulk_min_quantity: Optional[int] = None
    bulk_percent: Decimal = ZERO


@dataclass(frozen=True)
class LineItem:
    sku: str
    quantity: int


@dataclass
class Cart:
    """A shopper's cart. Adding a SKU that is already present increases its quantity."""

    items: list[LineItem] = field(default_factory=list)

    def add(self, sku: str, quantity: int = 1) -> "Cart":
        if quantity <= 0:
            raise ValueError("quantity must be positive")
        for index, item in enumerate(self.items):
            if item.sku == sku:
                self.items[index] = LineItem(sku, item.quantity + quantity)
                return self
        self.items.append(LineItem(sku, quantity))
        return self

    def is_empty(self) -> bool:
        return not self.items


class CouponKind(str, Enum):
    PERCENT = "percent"
    FIXED = "fixed"


# Coupons are applied in ascending order of rank (see README, "Coupon stacking").
APPLICATION_RANK = {
    CouponKind.FIXED: 0,
    CouponKind.PERCENT: 1,
}


@dataclass(frozen=True)
class Coupon:
    """A coupon code.

    For ``PERCENT`` coupons ``value`` is a percentage (``Decimal("10")`` is 10% off); for
    ``FIXED`` coupons it is an amount of money. ``expires_on`` is the last day the code is valid.
    """

    code: str
    kind: CouponKind
    value: Decimal
    min_spend: Decimal = ZERO
    expires_on: Optional[date] = None


@dataclass(frozen=True)
class PricedLine:
    sku: str
    quantity: int
    unit_price: Decimal
    gross: Decimal
    discount: Decimal

    @property
    def net(self) -> Decimal:
        return self.gross - self.discount


@dataclass(frozen=True)
class Quote:
    """The full price breakdown for a cart."""

    lines: tuple[PricedLine, ...]
    items_subtotal: Decimal
    line_discounts: Decimal
    coupon_discount: Decimal
    merchandise_total: Decimal
    shipping: Decimal
    tax: Decimal
    total: Decimal
    applied_coupons: tuple[str, ...] = ()

    def to_dict(self) -> dict:
        def money(value: Decimal) -> str:
            return f"{value:.2f}"

        return {
            "lines": [
                {
                    "sku": line.sku,
                    "quantity": line.quantity,
                    "unit_price": money(line.unit_price),
                    "gross": money(line.gross),
                    "discount": money(line.discount),
                }
                for line in self.lines
            ],
            "items_subtotal": money(self.items_subtotal),
            "line_discounts": money(self.line_discounts),
            "coupon_discount": money(self.coupon_discount),
            "merchandise_total": money(self.merchandise_total),
            "shipping": money(self.shipping),
            "tax": money(self.tax),
            "total": money(self.total),
            "applied_coupons": list(self.applied_coupons),
        }
