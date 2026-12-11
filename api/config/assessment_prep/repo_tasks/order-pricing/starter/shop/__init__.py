"""Checkout pricing for the Brightcart web store.

The public entry point is :class:`shop.pricing.PricingService`; :mod:`shop.cli` wraps it in a
JSON request handler used by the checkout API.
"""

from shop.pricing import PricingService

__all__ = ["PricingService"]
