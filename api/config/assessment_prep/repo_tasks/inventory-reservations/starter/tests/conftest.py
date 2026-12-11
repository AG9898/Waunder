from datetime import datetime, timezone

import pytest

from warehouse.clock import ManualClock
from warehouse.reservations import ReservationService
from warehouse.store import InMemoryStore
from warehouse.sweeper import ExpirySweeper

START = datetime(2026, 3, 1, 10, 0, tzinfo=timezone.utc)


@pytest.fixture
def clock():
    return ManualClock(START)


@pytest.fixture
def store():
    store = InMemoryStore()
    store.add_stock("WIDGET", 10)
    store.add_stock("GADGET", 4)
    return store


@pytest.fixture
def service(store, clock):
    return ReservationService(store, clock)


@pytest.fixture
def sweeper(store, clock, service):
    return ExpirySweeper(store, clock, events=service.events)
