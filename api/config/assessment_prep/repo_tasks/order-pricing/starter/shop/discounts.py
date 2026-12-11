"""Line-item pricing and bulk discounts."""

from __future__ import annotations

from decimal import Decimal

from shop.models import PricedLine, Product
from shop.money import ZERO, percent_of, round_money


def bulk_discount(product: Product, quantity: int, gross: Decimal) -> Decimal:
    """Return the bulk discount for a line, or zero when the product has none or the
    quantity is below its minimum."""
    if product.bulk_min_quantity is None or product.bulk_percent <= 0:
        return ZERO
    if quantity < product.bulk_min_quantity:
        return ZERO
    return round_money(percent_of(gross, product.bulk_percent))


def price_line(product: Product, quantity: int) -> PricedLine:
    """Price one cart line: unit price times quantity, minus any bulk discount."""
    if quantity <= 0:
        raise ValueError(f"{product.sku}: quantity must be positive")
    gross = product.unit_price * quantity
    discount = bulk_discount(product, quantity, gross)
    return PricedLine(
        sku=product.sku,
        quantity=quantity,
        unit_price=product.unit_price,
        gross=gross,
        discount=discount,
    )
