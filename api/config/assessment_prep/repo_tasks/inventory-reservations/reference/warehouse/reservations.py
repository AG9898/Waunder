"""The reservation service used by checkout."""

from __future__ import annotations

from datetime import datetime, timedelta
from typing import Optional

from warehouse.clock import Clock
from warehouse.errors import InsufficientStock, ReservationExpired, ReservationStateError
from warehouse.events import EventLog
from warehouse.models import Reservation, ReservationStatus
from warehouse.store import InMemoryStore

DEFAULT_TTL = timedelta(minutes=15)


def expire_reservation(store: InMemoryStore, reservation: Reservation, at: datetime, events: EventLog) -> None:
    """Mark an active reservation expired and return its units to available stock."""
    item = store.get_item(reservation.sku)
    item.reserved -= reservation.quantity
    reservation.status = ReservationStatus.EXPIRED
    store.save_item(item)
    store.save_reservation(reservation)
    events.record(at, "expired", reservation.id, reservation.sku, reservation.quantity)


class ReservationService:
    """Reserve, release and commit stock.

    Expired reservations are cleaned up lazily: before any operation on a SKU the service expires
    that SKU's lapsed reservations, so availability is correct even if the sweeper has not run.
    """

    def __init__(
        self,
        store: InMemoryStore,
        clock: Clock,
        *,
        default_ttl: timedelta = DEFAULT_TTL,
        events: Optional[EventLog] = None,
    ) -> None:
        if default_ttl <= timedelta(0):
            raise ValueError("default_ttl must be positive")
        self._store = store
        self._clock = clock
        self._default_ttl = default_ttl
        self.events = events if events is not None else EventLog()

    def available(self, sku: str) -> int:
        """Units of ``sku`` that can be reserved right now."""
        self._expire_due(sku, self._clock.now())
        return self._store.get_item(sku).available

    def reserve(
        self,
        sku: str,
        quantity: int,
        *,
        ttl: Optional[timedelta] = None,
        order_id: Optional[str] = None,
    ) -> Reservation:
        """Hold ``quantity`` units of ``sku`` for ``ttl`` (default: the service's TTL)."""
        if not isinstance(quantity, int) or isinstance(quantity, bool) or quantity <= 0:
            raise ValueError("quantity must be a positive integer")
        ttl = self._default_ttl if ttl is None else ttl
        if ttl <= timedelta(0):
            raise ValueError("ttl must be positive")

        now = self._clock.now()
        self._expire_due(sku, now)
        item = self._store.get_item(sku)
        if item.available < quantity:
            raise InsufficientStock(sku, quantity, item.available)

        item.reserved += quantity
        reservation = Reservation(
            id=self._store.next_reservation_id(),
            sku=sku,
            quantity=quantity,
            created_at=now,
            expires_at=now + ttl,
            order_id=order_id,
        )
        self._store.save_item(item)
        self._store.save_reservation(reservation)
        self.events.record(now, "reserved", reservation.id, sku, quantity)
        return reservation

    def release(self, reservation_id: str, quantity: Optional[int] = None) -> int:
        """Give some or all of a reservation's units back to available stock.

        With ``quantity`` omitted the whole reservation is released. With a ``quantity`` smaller
        than the reservation's, only those units are released and the reservation stays active
        (same expiry) holding the rest; releasing exactly the remaining quantity is a full release.

        Returns the number of units returned. Releasing a reservation that no longer holds stock
        returns 0; releasing a committed reservation is an error.
        """
        reservation = self._store.get_reservation(reservation_id)
        now = self._clock.now()
        self._expire_due(reservation.sku, now)

        if reservation.status is ReservationStatus.COMMITTED:
            raise ReservationStateError(f"{reservation_id} is already committed")
        if reservation.status is not ReservationStatus.ACTIVE:
            # Released or expired: the units are already back in stock.
            return 0

        if quantity is None:
            quantity = reservation.quantity
        elif (
            not isinstance(quantity, int)
            or isinstance(quantity, bool)
            or quantity <= 0
            or quantity > reservation.quantity
        ):
            raise ValueError(f"quantity must be between 1 and {reservation.quantity}")

        item = self._store.get_item(reservation.sku)
        item.reserved -= quantity
        if quantity == reservation.quantity:
            reservation.status = ReservationStatus.RELEASED
            kind = "released"
        else:
            reservation.quantity -= quantity
            kind = "partially_released"
        self._store.save_item(item)
        self._store.save_reservation(reservation)
        self.events.record(now, kind, reservation.id, reservation.sku, quantity)
        return quantity

    def commit(self, reservation_id: str) -> Reservation:
        """Convert a reservation into a shipment: the units leave the shelf for good."""
        reservation = self._store.get_reservation(reservation_id)
        now = self._clock.now()
        self._expire_due(reservation.sku, now)

        if reservation.status is ReservationStatus.EXPIRED:
            raise ReservationExpired(f"{reservation_id} expired at {reservation.expires_at.isoformat()}")
        if reservation.status is not ReservationStatus.ACTIVE:
            raise ReservationStateError(f"{reservation_id} is {reservation.status.value}")

        item = self._store.get_item(reservation.sku)
        item.on_hand -= reservation.quantity
        item.reserved -= reservation.quantity
        reservation.status = ReservationStatus.COMMITTED
        self._store.save_item(item)
        self._store.save_reservation(reservation)
        self.events.record(now, "committed", reservation.id, reservation.sku, reservation.quantity)
        return reservation

    def _expire_due(self, sku: str, now: datetime) -> None:
        for reservation in self._store.reservations_for(sku, ReservationStatus.ACTIVE):
            if not reservation.is_active_at(now):
                expire_reservation(self._store, reservation, now, self.events)
