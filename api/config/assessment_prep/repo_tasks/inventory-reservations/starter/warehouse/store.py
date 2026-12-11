"""In-memory persistence for stock and reservations.

The production store is backed by the inventory database; this implementation keeps the same
interface so the service and sweeper can be exercised without one. Records are returned by
reference: callers mutate them and then call the matching ``save_*`` method, which is a no-op
here but a write in the database-backed store.
"""

from __future__ import annotations

from typing import Iterator, Optional

from warehouse.errors import ReservationNotFound, UnknownSku
from warehouse.models import Reservation, ReservationStatus, StockItem


class InMemoryStore:
    def __init__(self) -> None:
        self._items: dict[str, StockItem] = {}
        self._reservations: dict[str, Reservation] = {}
        self._sequence = 0

    # -- stock ---------------------------------------------------------------------------------

    def add_stock(self, sku: str, quantity: int) -> StockItem:
        """Receive ``quantity`` units of ``sku``, creating the stock record if needed."""
        if quantity < 0:
            raise ValueError("received quantity cannot be negative")
        item = self._items.get(sku)
        if item is None:
            item = self._items[sku] = StockItem(sku=sku, on_hand=0)
        item.on_hand += quantity
        return item

    def get_item(self, sku: str) -> StockItem:
        try:
            return self._items[sku]
        except KeyError:
            raise UnknownSku(sku) from None

    def save_item(self, item: StockItem) -> None:
        self._items[item.sku] = item

    # -- reservations --------------------------------------------------------------------------

    def next_reservation_id(self) -> str:
        self._sequence += 1
        return f"R{self._sequence:06d}"

    def get_reservation(self, reservation_id: str) -> Reservation:
        try:
            return self._reservations[reservation_id]
        except KeyError:
            raise ReservationNotFound(reservation_id) from None

    def save_reservation(self, reservation: Reservation) -> None:
        self._reservations[reservation.id] = reservation

    def reservations_for(self, sku: str, status: Optional[ReservationStatus] = None) -> list[Reservation]:
        return [
            reservation
            for reservation in self._reservations.values()
            if reservation.sku == sku and (status is None or reservation.status is status)
        ]

    def active_reservations(self) -> list[Reservation]:
        """Every active reservation, oldest first. Returns a list, so callers may expire
        reservations while iterating."""
        return [r for r in self._reservations.values() if r.status is ReservationStatus.ACTIVE]

    def __iter__(self) -> Iterator[Reservation]:
        return iter(list(self._reservations.values()))
