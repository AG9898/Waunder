"""The expiry sweeper.

The reservation service expires lapsed reservations lazily, one SKU at a time, when that SKU is
touched. The sweeper runs on a schedule and expires every lapsed reservation at once, so slow-moving
SKUs do not show stale holds in stock reports.
"""

from __future__ import annotations

from datetime import datetime
from typing import Optional

from warehouse.clock import Clock, ensure_utc
from warehouse.events import EventLog
from warehouse.reservations import expire_reservation
from warehouse.store import InMemoryStore


class ExpirySweeper:
    def __init__(self, store: InMemoryStore, clock: Clock, *, events: Optional[EventLog] = None) -> None:
        self._store = store
        self._clock = clock
        self.events = events if events is not None else EventLog()

    def sweep(self, as_of: Optional[datetime] = None) -> list[str]:
        """Expire every reservation that has lapsed by ``as_of`` (default: now).

        ``as_of`` lets the scheduler replay a missed run for the time it should have happened.
        Returns the ids of the reservations expired by this run, oldest first.
        """
        cutoff = ensure_utc(as_of) if as_of is not None else self._clock.now()
        expired: list[str] = []
        for reservation in self._store.active_reservations():
            if not reservation.is_active_at(cutoff):
                expire_reservation(self._store, reservation, cutoff, self.events)
                expired.append(reservation.id)
        return expired

    def pending_count(self, as_of: Optional[datetime] = None) -> int:
        """How many active reservations have lapsed by ``as_of`` without being expired yet."""
        cutoff = ensure_utc(as_of) if as_of is not None else self._clock.now()
        return sum(1 for r in self._store.active_reservations() if not r.is_active_at(cutoff))
