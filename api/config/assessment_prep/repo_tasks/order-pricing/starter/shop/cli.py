"""JSON request handler for the checkout API, plus a small command-line entry point.

Request shape::

    {
      "items": [{"sku": "MUG", "quantity": 2}],
      "region": "CA",
      "coupons": ["TENPCT"],
      "shipping": "standard"
    }

The response is ``{"ok": true, "quote": {...}}`` with every amount as a two-decimal string, or
``{"ok": false, "error": "..."}`` for anything the shopper can fix.
"""

from __future__ import annotations

import json
import sys
from datetime import date
from decimal import Decimal
from typing import Any, Optional, TextIO

from shop.catalog import InMemoryCatalog
from shop.coupons import CouponBook
from shop.errors import PricingError
from shop.models import Cart, Coupon, CouponKind, Product
from shop.pricing import PricingService


def handle_quote_request(payload: dict[str, Any], service: PricingService) -> dict[str, Any]:
    try:
        cart = Cart()
        for item in payload.get("items", []):
            cart.add(str(item["sku"]), int(item.get("quantity", 1)))
        quote = service.quote(
            cart,
            str(payload.get("region", "")),
            coupon_codes=[str(code) for code in payload.get("coupons", [])],
            shipping_method=str(payload.get("shipping", "standard")),
        )
    except (PricingError, ValueError, KeyError) as exc:
        return {"ok": False, "error": str(exc)}
    return {"ok": True, "quote": quote.to_dict()}


def demo_service(today: Optional[date] = None) -> PricingService:
    """A service wired with a small demo catalog, for local experiments."""
    catalog = InMemoryCatalog(
        [
            Product("MUG", "Stoneware mug", Decimal("12.25")),
            Product("TEE", "Logo tee", Decimal("20.00"), bulk_min_quantity=3, bulk_percent=Decimal("10")),
            Product("LAMP", "Desk lamp", Decimal("50.00")),
        ]
    )
    coupons = CouponBook(
        [
            Coupon("TENPCT", CouponKind.PERCENT, Decimal("10")),
            Coupon("FIVEOFF", CouponKind.FIXED, Decimal("5.00")),
        ]
    )
    return PricingService(catalog, coupons, today=(lambda: today) if today else date.today)


def main(argv: Optional[list[str]] = None, stdin: TextIO = sys.stdin, stdout: TextIO = sys.stdout) -> int:
    """Read a JSON request from stdin and print the JSON response. Exit code 1 on errors."""
    del argv
    response = handle_quote_request(json.loads(stdin.read()), demo_service())
    stdout.write(json.dumps(response, indent=2) + "\n")
    return 0 if response["ok"] else 1


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
