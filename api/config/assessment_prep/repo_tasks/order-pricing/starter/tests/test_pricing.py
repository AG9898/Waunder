from decimal import Decimal

import pytest

from conftest import cart_of
from shop.errors import CouponStackingError, InvalidCoupon


def test_single_item_without_coupons(service):
    quote = service.quote(cart_of(("MUG", 1)), "OR")
    assert quote.items_subtotal == Decimal("12.25")
    assert quote.merchandise_total == Decimal("12.25")
    assert quote.shipping == Decimal("5.99")
    assert quote.tax == Decimal("0.00")
    assert quote.total == Decimal("18.24")


def test_bulk_discount_applies_at_minimum_quantity(service):
    quote = service.quote(cart_of(("TEE", 3)), "OR")
    assert quote.items_subtotal == Decimal("60.00")
    assert quote.line_discounts == Decimal("6.00")
    assert quote.merchandise_total == Decimal("54.00")
    assert quote.shipping == Decimal("0.00")


def test_percentage_coupon(service):
    quote = service.quote(cart_of(("LAMP", 1)), "OR", coupon_codes=["TENPCT"])
    assert quote.coupon_discount == Decimal("5.00")
    assert quote.merchandise_total == Decimal("45.00")


def test_percentage_and_fixed_coupons_stack(service):
    quote = service.quote(cart_of(("LAMP", 1)), "OR", coupon_codes=["FIVEOFF", "TENPCT"])
    assert quote.coupon_discount == Decimal("10.00")
    assert quote.merchandise_total == Decimal("40.00")


def test_two_percentage_coupons_are_rejected(service):
    with pytest.raises(CouponStackingError):
        service.quote(cart_of(("LAMP", 1)), "OR", coupon_codes=["TENPCT", "WELCOME15"])


def test_unknown_coupon_is_rejected(service):
    with pytest.raises(InvalidCoupon):
        service.quote(cart_of(("MUG", 1)), "OR", coupon_codes=["NOPE"])


def test_express_shipping_is_never_free(service):
    quote = service.quote(cart_of(("LAMP", 2)), "OR", shipping_method="express")
    assert quote.shipping == Decimal("14.99")
