from datetime import date
from decimal import Decimal

import pytest

from shop.catalog import InMemoryCatalog
from shop.coupons import CouponBook
from shop.models import Cart, Coupon, CouponKind, Product
from shop.pricing import PricingService

TODAY = date(2026, 6, 1)


@pytest.fixture
def catalog():
    return InMemoryCatalog(
        [
            Product("MUG", "Stoneware mug", Decimal("12.25")),
            Product("TEE", "Logo tee", Decimal("20.00"), bulk_min_quantity=3, bulk_percent=Decimal("10")),
            Product("LAMP", "Desk lamp", Decimal("50.00")),
            Product("BOOK", "Paperback", Decimal("4.24")),
        ]
    )


@pytest.fixture
def coupons():
    return CouponBook(
        [
            Coupon("TENPCT", CouponKind.PERCENT, Decimal("10")),
            Coupon("WELCOME15", CouponKind.PERCENT, Decimal("15")),
            Coupon("FIVEOFF", CouponKind.FIXED, Decimal("5.00")),
            Coupon("OLD10", CouponKind.PERCENT, Decimal("10"), expires_on=date(2026, 1, 31)),
        ]
    )


@pytest.fixture
def service(catalog, coupons):
    return PricingService(catalog, coupons, today=lambda: TODAY)


def cart_of(*items):
    cart = Cart()
    for sku, quantity in items:
        cart.add(sku, quantity)
    return cart
