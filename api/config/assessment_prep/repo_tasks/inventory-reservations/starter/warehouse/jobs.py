"""Entry points called by the job scheduler and the checkout API.

Payloads are JSON objects. Timestamps are ISO 8601 strings; the scheduler sends them either with
an offset (``2026-03-01T10:00:00+00:00``, ``...Z``) or, for older job definitions, without one.
"""

from __future__ import annotations

from datetime import datetime, timedelta
from typing import Any

from warehouse.errors import InventoryError
from warehouse.reservations import ReservationService
from warehouse.sweeper import ExpirySweeper


def _parse_timestamp(value: str) -> datetime:
    try:
        return datetime.fromisoformat(value)
    except ValueError as exc:
        raise ValueError(f"not an ISO 8601 timestamp: {value!r}") from exc


def handle_sweep_job(payload: dict[str, Any], sweeper: ExpirySweeper) -> dict[str, Any]:
    """Run the expiry sweep. ``payload["as_of"]`` is optional."""
    as_of = _parse_timestamp(payload["as_of"]) if payload.get("as_of") else None
    expired = sweeper.sweep(as_of=as_of)
    return {"ok": True, "expired": expired, "count": len(expired)}


def handle_reserve_request(payload: dict[str, Any], service: ReservationService) -> dict[str, Any]:
    try:
        ttl = timedelta(seconds=int(payload["ttl_seconds"])) if payload.get("ttl_seconds") else None
        reservation = service.reserve(
            str(payload["sku"]),
            int(payload["quantity"]),
            ttl=ttl,
            order_id=payload.get("order_id"),
        )
    except (InventoryError, ValueError, KeyError) as exc:
        return {"ok": False, "error": f"{type(exc).__name__}: {exc}"}
    return {"ok": True, "reservation": reservation.to_dict()}


def handle_release_request(payload: dict[str, Any], service: ReservationService) -> dict[str, Any]:
    try:
        released = service.release(str(payload["reservation_id"]))
    except (InventoryError, KeyError) as exc:
        return {"ok": False, "error": f"{type(exc).__name__}: {exc}"}
    return {"ok": True, "released": released}
