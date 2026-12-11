"""JSON request handlers used by the checkout and parcel-tracking services."""
from __future__ import annotations

from datetime import date
from typing import Any

from delivery.errors import EstimateError
from delivery.models import Order
from delivery.service import DeliveryEstimator
from delivery.timeutils import parse_timestamp

REQUIRED_FIELDS = ("order_id", "warehouse_id", "carrier", "service", "destination_region", "placed_at")


def _order_from(payload: dict[str, Any]) -> Order:
    missing = [f for f in REQUIRED_FIELDS if not payload.get(f)]
    if missing:
        raise EstimateError(f"missing fields: {', '.join(missing)}")
    return Order(
        order_id=str(payload["order_id"]),
        warehouse_id=str(payload["warehouse_id"]),
        carrier=str(payload["carrier"]),
        service=str(payload["service"]),
        destination_region=str(payload["destination_region"]),
        placed_at=parse_timestamp(str(payload["placed_at"])),
    )


def handle_estimate(payload: dict[str, Any], estimator: DeliveryEstimator) -> tuple[int, dict[str, Any]]:
    """``POST /estimates``. Returns ``(status, body)``."""
    try:
        order = _order_from(payload)
        return 200, estimator.estimate(order).to_dict()
    except (EstimateError, ValueError) as exc:
        return 400, {"error": type(exc).__name__, "detail": str(exc)}


def handle_reestimate(payload: dict[str, Any], estimator: DeliveryEstimator) -> tuple[int, dict[str, Any]]:
    """``POST /estimates/handover``: payload is an order plus ``handed_over_on`` (YYYY-MM-DD)."""
    try:
        order = _order_from(payload)
        handed_over_on = date.fromisoformat(str(payload.get("handed_over_on", "")))
        return 200, estimator.reestimate(order, handed_over_on).to_dict()
    except (EstimateError, ValueError) as exc:
        return 400, {"error": type(exc).__name__, "detail": str(exc)}
