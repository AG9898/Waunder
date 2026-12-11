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



def test_b3_coupon_takes_order_below_free_shipping():
    quote = make_service().quote(cart_of(("LAMP", 1)), "OR", coupon_codes=["TENPCT"])
    assert quote.shipping == Decimal("5.99")
    assert quote.total == Decimal("50.99")


def test_b3_bulk_discount_takes_order_below_free_shipping():
    quote = make_service().quote(cart_of(("KIT", 4)), "OR")
    assert quote.merchandise_total == Decimal("46.80")
    assert quote.shipping == Decimal("5.99")
    assert quote.total == Decimal("52.79")


def test_b3_exactly_threshold_after_coupon_ships_free():
    quote = make_service().quote(cart_of(("LAMP", 1), ("TEE", 1)), "OR", coupon_codes=["TAKE20"])
    assert quote.merchandise_total == Decimal("50.00")
    assert quote.shipping == Decimal("0")


def test_b3_taxed_total_with_paid_shipping():
    quote = make_service().quote(cart_of(("LAMP", 1)), "CA", coupon_codes=["TENPCT"])
    assert quote.tax == Decimal("3.26")
    assert quote.shipping == Decimal("5.99")
    assert quote.total == Decimal("54.25")


def test_regression_threshold_is_inclusive_without_discounts():
    quote = make_service().quote(cart_of(("LAMP", 1)), "OR")
    assert quote.shipping == Decimal("0")
    assert quote.total == Decimal("50.00")


def test_regression_just_under_threshold_pays_shipping():
    quote = make_service().quote(cart_of(("MUG", 4)), "OR")
    assert quote.merchandise_total == Decimal("49.00")
    assert quote.shipping == Decimal("5.99")


def test_regression_express_and_unknown_methods():
    service = make_service()
    assert service.quote(cart_of(("LAMP", 3)), "OR", shipping_method="express").shipping == Decimal("14.99")
    with pytest.raises(ValueError):
        service.quote(cart_of(("LAMP", 1)), "OR", shipping_method="drone")
