"""An append-only audit log of reservation state changes."""

from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime
from typing import Iterator, Optional


@dataclass(frozen=True)
class Event:
    at: datetime
    kind: str
    reservation_id: str
    sku: str
    quantity: int


class EventLog:
    def __init__(self) -> None:
        self._events: list[Event] = []

    def record(self, at: datetime, kind: str, reservation_id: str, sku: str, quantity: int) -> Event:
        event = Event(at=at, kind=kind, reservation_id=reservation_id, sku=sku, quantity=quantity)
        self._events.append(event)
        return event

    def for_reservation(self, reservation_id: str) -> list[Event]:
        return [event for event in self._events if event.reservation_id == reservation_id]

    def kinds(self, reservation_id: Optional[str] = None) -> list[str]:
        events = self._events if reservation_id is None else self.for_reservation(reservation_id)
        return [event.kind for event in events]

    def __iter__(self) -> Iterator[Event]:
        return iter(self._events)

    def __len__(self) -> int:
        return len(self._events)
