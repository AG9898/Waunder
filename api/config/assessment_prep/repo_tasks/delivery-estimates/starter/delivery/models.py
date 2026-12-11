"""Data types used by the estimator."""
from __future__ import annotations

from dataclasses import dataclass
from datetime import date, datetime


@dataclass(frozen=True)
class Order:
    """An order to estimate.

    ``placed_at`` must be timezone-aware (it is normally UTC, straight from the order service).
    """

    order_id: str
    warehouse_id: str
    carrier: str
    service: str
    destination_region: str
    placed_at: datetime


@dataclass(frozen=True)
class QuoteKey:
    """Everything an estimate depends on once the order's processing day is known."""

    warehouse_id: str
    carrier: str
    service: str
    destination_region: str
    order_day: date


@dataclass(frozen=True)
class Estimate:
    """A promised delivery for one order."""

    order_id: str
    ship_date: date
    delivery_date: date
    destination_region: str
    from_cache: bool = False

    def to_dict(self) -> dict[str, object]:
        return {
            "order_id": self.order_id,
            "ship_date": self.ship_date.isoformat(),
            "delivery_date": self.delivery_date.isoformat(),
            "destination_region": self.destination_region,
        }
