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



def test_b2_release_after_sweep_returns_nothing():
    clock, store, service, sweeper = make_world()
    reservation = service.reserve("WIDGET", 5)
    clock.advance(minutes=30)
    assert sweeper.sweep() == [reservation.id]
    assert service.release(reservation.id) == 0
    assert store.get_item("WIDGET").reserved == 0
    assert service.available("WIDGET") == 10
    assert store.get_reservation(reservation.id).status is ReservationStatus.EXPIRED


def test_b2_release_after_lazy_expiry_returns_nothing():
    clock, store, service, _ = make_world()
    reservation = service.reserve("WIDGET", 5)
    clock.advance(hours=1)
    assert service.release(reservation.id) == 0
    assert service.available("WIDGET") == 10


def test_b2_other_holds_survive_release_of_expired():
    clock, store, service, _ = make_world()
    stale = service.reserve("WIDGET", 5)
    clock.advance(minutes=10)
    live = service.reserve("WIDGET", 3)
    clock.advance(minutes=10)
    assert service.release(stale.id) == 0
    assert service.available("WIDGET") == 7
    assert store.get_item("WIDGET").reserved == 3
    assert store.get_reservation(live.id).status is ReservationStatus.ACTIVE


def test_regression_release_twice():
    clock, store, service, _ = make_world()
    reservation = service.reserve("WIDGET", 4)
    assert service.release(reservation.id) == 4
    assert service.release(reservation.id) == 0
    assert service.available("WIDGET") == 10
    assert service.events.kinds(reservation.id) == ["reserved", "released"]


def test_regression_release_committed_is_an_error():
    clock, store, service, _ = make_world()
    reservation = service.reserve("WIDGET", 4)
    service.commit(reservation.id)
    with pytest.raises(ReservationStateError):
        service.release(reservation.id)
    assert store.get_item("WIDGET").available == 6


def test_regression_unknown_reservation():
    _, _, service, _ = make_world()
    with pytest.raises(ReservationNotFound):
        service.release("R999999")
