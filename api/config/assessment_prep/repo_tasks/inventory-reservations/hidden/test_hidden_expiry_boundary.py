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



def test_b1_available_at_exact_expiry_with_custom_ttl():
    clock, store, service, _ = make_world()
    service.reserve("WIDGET", 6, ttl=timedelta(minutes=5))
    clock.advance(minutes=5)
    assert service.available("WIDGET") == 10


def test_b1_full_stock_reservable_at_exact_expiry():
    clock, store, service, _ = make_world(widgets=4)
    service.reserve("WIDGET", 4)
    clock.advance(minutes=15)
    fresh = service.reserve("WIDGET", 4)
    assert fresh.status is ReservationStatus.ACTIVE
    assert store.get_item("WIDGET").reserved == 4


def test_b1_commit_at_exact_expiry_is_rejected():
    clock, store, service, _ = make_world()
    reservation = service.reserve("WIDGET", 2)
    clock.advance(minutes=15)
    with pytest.raises(ReservationExpired):
        service.commit(reservation.id)
    assert store.get_item("WIDGET").on_hand == 10


def test_b1_sweeper_expires_at_exact_expiry():
    clock, store, service, sweeper = make_world()
    reservation = service.reserve("WIDGET", 2)
    assert sweeper.sweep(as_of=reservation.expires_at) == [reservation.id]
    assert sweeper.pending_count(as_of=reservation.expires_at) == 0


def test_regression_held_one_microsecond_before_expiry():
    clock, store, service, sweeper = make_world()
    reservation = service.reserve("WIDGET", 7)
    clock.set(reservation.expires_at - timedelta(microseconds=1))
    assert service.available("WIDGET") == 3
    assert sweeper.sweep() == []
    with pytest.raises(InsufficientStock):
        service.reserve("WIDGET", 4)


def test_regression_commit_before_expiry():
    clock, store, service, _ = make_world()
    reservation = service.reserve("WIDGET", 3)
    clock.advance(minutes=14)
    service.commit(reservation.id)
    item = store.get_item("WIDGET")
    assert (item.on_hand, item.reserved) == (7, 0)
