"""Domain models: stock records and reservations."""

from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime
from enum import Enum
from typing import Optional


@dataclass
class StockItem:
    """Physical stock for one SKU.

    ``on_hand`` is what is on the shelf; ``reserved`` is the part of it held by active
    reservations. Only ``available`` units can be reserved.
    """

    sku: str
    on_hand: int
    reserved: int = 0

    @property
    def available(self) -> int:
        return self.on_hand - self.reserved


class ReservationStatus(str, Enum):
    ACTIVE = "active"
    RELEASED = "released"
    EXPIRED = "expired"
    COMMITTED = "committed"


@dataclass
class Reservation:
    """A hold on ``quantity`` units of ``sku`` until ``expires_at``.

    ``expires_at`` is the first instant at which the reservation no longer holds stock.
    """

    id: str
    sku: str
    quantity: int
    created_at: datetime
    expires_at: datetime
    status: ReservationStatus = ReservationStatus.ACTIVE
    order_id: Optional[str] = None

    def is_active_at(self, moment: datetime) -> bool:
        """Whether the reservation still holds its units at ``moment``."""
        return self.status is ReservationStatus.ACTIVE and moment <= self.expires_at

    def to_dict(self) -> dict:
        return {
            "id": self.id,
            "sku": self.sku,
            "quantity": self.quantity,
            "created_at": self.created_at.isoformat(),
            "expires_at": self.expires_at.isoformat(),
            "status": self.status.value,
            "order_id": self.order_id,
        }
