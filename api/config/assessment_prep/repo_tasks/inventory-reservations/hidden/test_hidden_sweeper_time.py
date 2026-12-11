from datetime import datetime, timedelta, timezone

import pytest

from warehouse.clock import ManualClock
from warehouse.errors import (
    InsufficientStock,
    ReservationExpired,
    ReservationNotFound,
    ReservationStateError,
)
from warehouse.models import ReservationStatus
from warehouse.reservations import ReservationService
from warehouse.store import InMemoryStore
from warehouse.sweeper import ExpirySweeper

START = datetime(2026, 3, 1, 10, 0, tzinfo=timezone.utc)


def make_world(widgets=10):
    clock = ManualClock(START)
    store = InMemoryStore()
    store.add_stock("WIDGET", widgets)
    service = ReservationService(store, clock)
    sweeper = ExpirySweeper(store, clock, events=service.events)
    return clock, store, service, sweeper


from warehouse.jobs import handle_sweep_job


def test_b3_naive_as_of_is_treated_as_utc():
    clock, store, service, sweeper = make_world()
    reservation = service.reserve("WIDGET", 2)
    assert sweeper.sweep(as_of=datetime(2026, 3, 1, 10, 20)) == [reservation.id]
    assert store.get_item("WIDGET").reserved == 0


def test_b3_naive_as_of_before_expiry_keeps_reservation():
    clock, store, service, sweeper = make_world()
    service.reserve("WIDGET", 2)
    assert sweeper.sweep(as_of=datetime(2026, 3, 1, 10, 10)) == []
    assert sweeper.pending_count(as_of=datetime(2026, 3, 1, 10, 10)) == 0
    assert store.get_item("WIDGET").reserved == 2


def test_b3_job_with_offsetless_timestamp():
    clock, store, service, sweeper = make_world()
    reservation = service.reserve("WIDGET", 2)
    response = handle_sweep_job({"as_of": "2026-03-01T10:30:00"}, sweeper)
    assert response == {"ok": True, "expired": [reservation.id], "count": 1}


def test_b3_offset_timestamp_is_converted_not_relabelled():
    clock, store, service, sweeper = make_world()
    reservation = service.reserve("WIDGET", 2)
    # 10:05 at UTC-08:00 is 18:05 UTC, long after the 10:15 UTC expiry.
    pacific = timezone(timedelta(hours=-8))
    assert sweeper.sweep(as_of=datetime(2026, 3, 1, 10, 5, tzinfo=pacific)) == [reservation.id]


def test_regression_sweep_defaults_to_clock():
    clock, store, service, sweeper = make_world()
    reservation = service.reserve("WIDGET", 2)
    assert sweeper.sweep() == []
    clock.advance(minutes=16)
    assert sweeper.sweep() == [reservation.id]
    assert service.events.kinds(reservation.id) == ["reserved", "expired"]


def test_regression_sweep_with_nothing_active_accepts_any_timestamp():
    clock, store, service, sweeper = make_world()
    assert sweeper.sweep(as_of=datetime(2026, 3, 2, 0, 0)) == []
    assert handle_sweep_job({}, sweeper) == {"ok": True, "expired": [], "count": 0}
