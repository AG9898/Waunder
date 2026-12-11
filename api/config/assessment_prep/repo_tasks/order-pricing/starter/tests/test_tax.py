from decimal import Decimal

import pytest

from conftest import cart_of
from shop.errors import UnknownRegion
from shop.tax import compute_tax


def test_tax_on_whole_cent_result():
    assert compute_tax(Decimal("100.00"), "CA") == Decimal("7.25")


def test_tax_rounds_half_cent_up():
    assert compute_tax(Decimal("4.24"), "TX") == Decimal("0.27")


def test_tax_exempt_region():
    assert compute_tax(Decimal("80.00"), "or") == Decimal("0.00")


def test_unknown_region_is_rejected():
    with pytest.raises(UnknownRegion):
        compute_tax(Decimal("10.00"), "ZZ")


def test_quote_includes_tax_on_merchandise_only(service):
    quote = service.quote(cart_of(("MUG", 2)), "CA")
    assert quote.merchandise_total == Decimal("24.50")
    assert quote.tax == Decimal("1.78")
    assert quote.total == Decimal("32.27")
