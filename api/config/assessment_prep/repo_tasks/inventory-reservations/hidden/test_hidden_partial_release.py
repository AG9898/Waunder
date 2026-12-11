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



def test_b4_partial_release_keeps_reservation_active():
    clock, store, service, _ = make_world()
    reservation = service.reserve("WIDGET", 6)
    original_expiry = reservation.expires_at
    clock.advance(minutes=5)
    assert service.release(reservation.id, quantity=4) == 4
    stored = store.get_reservation(reservation.id)
    assert stored.status is ReservationStatus.ACTIVE
    assert stored.quantity == 2
    assert stored.expires_at == original_expiry
    assert service.available("WIDGET") == 8


def test_b4_releasing_the_remainder_is_a_full_release():
    clock, store, service, _ = make_world()
    reservation = service.reserve("WIDGET", 5)
    assert service.release(reservation.id, quantity=2) == 2
    assert service.release(reservation.id, quantity=3) == 3
    assert store.get_reservation(reservation.id).status is ReservationStatus.RELEASED
    assert service.available("WIDGET") == 10
    assert service.release(reservation.id, quantity=1) == 0


@pytest.mark.parametrize("bad", [0, -1, 6])
def test_b4_invalid_quantity_changes_nothing(bad):
    clock, store, service, _ = make_world()
    reservation = service.reserve("WIDGET", 5)
    with pytest.raises(ValueError):
        service.release(reservation.id, quantity=bad)
    assert store.get_reservation(reservation.id).quantity == 5
    assert store.get_reservation(reservation.id).status is ReservationStatus.ACTIVE
    assert service.available("WIDGET") == 5


def test_b4_commit_after_partial_release_ships_the_rest():
    clock, store, service, _ = make_world()
    reservation = service.reserve("WIDGET", 5)
    service.release(reservation.id, quantity=1)
    service.commit(reservation.id)
    item = store.get_item("WIDGET")
    assert (item.on_hand, item.reserved) == (6, 0)


def test_b4_expiry_after_partial_release_returns_only_the_rest():
    clock, store, service, sweeper = make_world()
    reservation = service.reserve("WIDGET", 5)
    service.release(reservation.id, quantity=2)
    clock.advance(hours=1)
    assert sweeper.sweep() == [reservation.id]
    item = store.get_item("WIDGET")
    assert (item.on_hand, item.reserved) == (10, 0)
