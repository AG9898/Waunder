from datetime import date
from decimal import Decimal

import pytest

from shop.catalog import InMemoryCatalog
from shop.coupons import CouponBook
from shop.models import Cart, Coupon, CouponKind, Product
from shop.pricing import PricingService


def make_service():
    catalog = InMemoryCatalog(
        [
            Product("MUG", "Stoneware mug", Decimal("12.25")),
            Product("TEE", "Logo tee", Decimal("20.00"), bulk_min_quantity=3, bulk_percent=Decimal("10")),
            Product("LAMP", "Desk lamp", Decimal("50.00")),
            Product("BOOK", "Paperback", Decimal("4.24")),
            Product("SOCK", "Wool socks", Decimal("2.00")),
            Product("PEN", "Gel pen", Decimal("1.05"), bulk_min_quantity=10, bulk_percent=Decimal("5")),
            Product("KIT", "Craft kit", Decimal("13.00"), bulk_min_quantity=4, bulk_percent=Decimal("10")),
        ]
    )
    coupons = CouponBook(
        [
            Coupon("TENPCT", CouponKind.PERCENT, Decimal("10")),
            Coupon("WELCOME15", CouponKind.PERCENT, Decimal("15")),
            Coupon("FIVEOFF", CouponKind.FIXED, Decimal("5.00")),
            Coupon("TAKE20", CouponKind.FIXED, Decimal("20.00"), min_spend=Decimal("60.00")),
            Coupon("OLD10", CouponKind.PERCENT, Decimal("10"), expires_on=date(2026, 1, 31)),
        ]
    )
    return PricingService(catalog, coupons, today=lambda: date(2026, 6, 1))


def cart_of(*items):
    cart = Cart()
    for sku, quantity in items:
        cart.add(sku, quantity)
    return cart


from shop.errors import InvalidCoupon


def test_b2_percentage_applies_before_fixed():
    quote = make_service().quote(cart_of(("TEE", 1), ("LAMP", 1)), "OR", coupon_codes=["FIVEOFF", "WELCOME15"])
    assert quote.coupon_discount == Decimal("15.50")
    assert quote.merchandise_total == Decimal("54.50")


def test_b2_typed_order_does_not_matter():
    service = make_service()
    cart = cart_of(("TEE", 1), ("LAMP", 1))
    first = service.quote(cart, "OR", coupon_codes=["WELCOME15", "FIVEOFF"])
    second = service.quote(cart, "OR", coupon_codes=["FIVEOFF", "WELCOME15"])
    assert first.merchandise_total == second.merchandise_total == Decimal("54.50")


def test_b2_applied_coupons_listed_in_application_order():
    quote = make_service().quote(cart_of(("LAMP", 1)), "OR", coupon_codes=["fiveoff", "TENPCT"])
    assert quote.applied_coupons == ("TENPCT", "FIVEOFF")


def test_b2_percentage_uses_subtotal_after_bulk_discount():
    quote = make_service().quote(cart_of(("TEE", 3)), "OR", coupon_codes=["FIVEOFF", "TENPCT"])
    assert quote.line_discounts == Decimal("6.00")
    assert quote.merchandise_total == Decimal("43.60")


def test_regression_single_fixed_coupon():
    quote = make_service().quote(cart_of(("MUG", 1)), "OR", coupon_codes=["FIVEOFF"])
    assert quote.merchandise_total == Decimal("7.25")
    assert quote.applied_coupons == ("FIVEOFF",)


def test_regression_fixed_coupon_never_goes_negative():
    quote = make_service().quote(cart_of(("SOCK", 1)), "OR", coupon_codes=["FIVEOFF"])
    assert quote.coupon_discount == Decimal("2.00")
    assert quote.merchandise_total == Decimal("0")
    assert quote.tax == Decimal("0")


def test_regression_expired_and_min_spend_coupons_rejected():
    service = make_service()
    with pytest.raises(InvalidCoupon):
        service.quote(cart_of(("LAMP", 1)), "OR", coupon_codes=["OLD10"])
    with pytest.raises(InvalidCoupon):
        service.quote(cart_of(("MUG", 1)), "OR", coupon_codes=["TAKE20"])
