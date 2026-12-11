"""Sales tax by shipping region.

Rates are stored as percentages, exactly as the finance team publishes them, so that the table
can be diffed against their spreadsheet without conversion.
"""

from __future__ import annotations

from decimal import Decimal

from shop.errors import UnknownRegion
from shop.money import ZERO, percent_of, round_money

TAX_RATES_PERCENT: dict[str, Decimal] = {
    "CA": Decimal("7.25"),
    "NY": Decimal("8.875"),
    "TX": Decimal("6.25"),
    "WA": Decimal("6.5"),
    "OR": Decimal("0"),
}


def tax_rate(region: str) -> Decimal:
    """The sales-tax percentage for ``region`` (a two-letter code, any case)."""
    try:
        return TAX_RATES_PERCENT[region.strip().upper()]
    except KeyError:
        raise UnknownRegion(f"no tax rate configured for region {region!r}") from None


def compute_tax(taxable_amount: Decimal, region: str) -> Decimal:
    """Sales tax on ``taxable_amount``, rounded to the cent. Shipping is not taxable."""
    rate = tax_rate(region)
    if taxable_amount <= 0 or rate == 0:
        return ZERO
    return round_money(percent_of(taxable_amount, rate))
