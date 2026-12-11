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


from shop.tax import compute_tax


def test_b1_tax_half_cent_in_another_region():
    assert compute_tax(Decimal("2.00"), "CA") == Decimal("0.15")


def test_b1_quote_tax_half_cent():
    quote = make_service().quote(cart_of(("BOOK", 1)), "TX")
    assert quote.tax == Decimal("0.27")
    assert quote.total == Decimal("10.50")


def test_b1_percentage_coupon_rounds_half_up():
    quote = make_service().quote(cart_of(("MUG", 1)), "OR", coupon_codes=["TENPCT"])
    assert quote.coupon_discount == Decimal("1.23")
    assert quote.merchandise_total == Decimal("11.02")


def test_b1_bulk_discount_rounds_half_up():
    quote = make_service().quote(cart_of(("PEN", 10)), "OR")
    assert quote.line_discounts == Decimal("0.53")
    assert quote.merchandise_total == Decimal("9.97")


def test_regression_tax_without_a_half_cent_tie():
    assert compute_tax(Decimal("100.00"), "NY") == Decimal("8.88")
    assert compute_tax(Decimal("10.00"), "WA") == Decimal("0.65")


def test_regression_tax_on_zero_amount_and_exempt_region():
    assert compute_tax(Decimal("0.00"), "CA") == Decimal("0")
    assert compute_tax(Decimal("19.99"), "OR") == Decimal("0")
