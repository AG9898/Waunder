"""The checkout pricing service."""

from __future__ import annotations

from datetime import date
from decimal import Decimal
from typing import Callable, Sequence

from shop.catalog import InMemoryCatalog
from shop.coupons import CouponBook, coupon_discount
from shop.discounts import price_line
from shop.models import Cart, PricedLine, Quote
from shop.money import ZERO
from shop.shipping import shipping_cost
from shop.tax import compute_tax


class PricingService:
    """Prices a cart: line items, bulk discounts, coupons, shipping and tax.

    ``today`` is injectable so coupon expiry can be tested without depending on the real date.
    """

    def __init__(
        self,
        catalog: InMemoryCatalog,
        coupons: CouponBook,
        *,
        today: Callable[[], date] = date.today,
    ) -> None:
        self._catalog = catalog
        self._coupons = coupons
        self._today = today

    def quote(
        self,
        cart: Cart,
        region: str,
        *,
        coupon_codes: Sequence[str] = (),
        shipping_method: str = "standard",
    ) -> Quote:
        if cart.is_empty():
            raise ValueError("cannot price an empty cart")

        lines = self._price_lines(cart)
        items_subtotal = sum((line.gross for line in lines), ZERO)
        line_discounts = sum((line.discount for line in lines), ZERO)
        subtotal = items_subtotal - line_discounts

        coupons = self._coupons.resolve(coupon_codes, subtotal=subtotal, today=self._today())
        remaining = subtotal
        total_coupon_discount = ZERO
        for coupon in coupons:
            discount = coupon_discount(remaining, coupon)
            remaining -= discount
            total_coupon_discount += discount
        merchandise_total = remaining

        shipping = shipping_cost(merchandise_total, shipping_method)
        tax = compute_tax(merchandise_total, region)

        return Quote(
            lines=tuple(lines),
            items_subtotal=items_subtotal,
            line_discounts=line_discounts,
            coupon_discount=total_coupon_discount,
            merchandise_total=merchandise_total,
            shipping=shipping,
            tax=tax,
            total=merchandise_total + shipping + tax,
            applied_coupons=tuple(coupon.code for coupon in coupons),
        )

    def _price_lines(self, cart: Cart) -> list[PricedLine]:
        return [price_line(self._catalog.get(item.sku), item.quantity) for item in cart.items]


def quote_total(service: PricingService, cart: Cart, region: str, **options) -> Decimal:
    """Convenience wrapper returning only the grand total."""
    return service.quote(cart, region, **options).total
