"""Coupon lookup, validation and application."""

from __future__ import annotations

from datetime import date
from decimal import Decimal
from typing import Iterable, Sequence

from shop.errors import CouponStackingError, InvalidCoupon
from shop.models import APPLICATION_RANK, Coupon, CouponKind
from shop.money import ZERO, percent_of, round_money


class CouponBook:
    """The set of coupon codes currently configured for the store."""

    def __init__(self, coupons: Iterable[Coupon] = ()) -> None:
        self._by_code: dict[str, Coupon] = {}
        for coupon in coupons:
            self._by_code[self._normalize(coupon.code)] = coupon

    def lookup(self, code: str) -> Coupon:
        try:
            return self._by_code[self._normalize(code)]
        except KeyError:
            raise InvalidCoupon(f"coupon {code!r} does not exist") from None

    def resolve(self, codes: Sequence[str], *, subtotal: Decimal, today: date) -> list[Coupon]:
        """Validate the codes a shopper entered and return them in application order.

        ``subtotal`` is the cart subtotal after line-item discounts; it is what each coupon's
        minimum spend is checked against. Entering the same code twice applies it once.
        """
        coupons: list[Coupon] = []
        seen_codes: set[str] = set()
        seen_kinds: set[CouponKind] = set()
        for code in codes:
            normalized = self._normalize(code)
            if not normalized or normalized in seen_codes:
                continue
            coupon = self.lookup(normalized)
            if coupon.expires_on is not None and today > coupon.expires_on:
                raise InvalidCoupon(f"coupon {coupon.code} expired on {coupon.expires_on.isoformat()}")
            if subtotal < coupon.min_spend:
                raise InvalidCoupon(f"coupon {coupon.code} requires a minimum spend of {coupon.min_spend}")
            if coupon.kind in seen_kinds:
                raise CouponStackingError(f"only one {coupon.kind.value} coupon can be used per order")
            seen_codes.add(normalized)
            seen_kinds.add(coupon.kind)
            coupons.append(coupon)
        return sorted(coupons, key=lambda coupon: APPLICATION_RANK[coupon.kind])

    @staticmethod
    def _normalize(code: str) -> str:
        return code.strip().upper()


def coupon_discount(amount: Decimal, coupon: Coupon) -> Decimal:
    """The discount ``coupon`` gives on ``amount``. Never more than ``amount`` itself."""
    if amount <= 0:
        return ZERO
    if coupon.kind is CouponKind.PERCENT:
        return min(round_money(percent_of(amount, coupon.value)), amount)
    return min(coupon.value, amount)
