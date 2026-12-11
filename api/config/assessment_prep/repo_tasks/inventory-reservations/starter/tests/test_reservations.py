import pytest

from warehouse.errors import InsufficientStock, ReservationStateError
from warehouse.models import ReservationStatus


def test_reserve_reduces_available(service):
    service.reserve("WIDGET", 3)
    assert service.available("WIDGET") == 7


def test_cannot_reserve_more_than_available(service):
    service.reserve("GADGET", 3)
    with pytest.raises(InsufficientStock):
        service.reserve("GADGET", 2)


def test_release_returns_units(service):
    reservation = service.reserve("WIDGET", 4)
    assert service.release(reservation.id) == 4
    assert service.available("WIDGET") == 10
    assert service.release(reservation.id) == 0


def test_commit_takes_units_off_the_shelf(service, store):
    reservation = service.reserve("WIDGET", 2)
    service.commit(reservation.id)
    assert store.get_item("WIDGET").on_hand == 8
    assert service.available("WIDGET") == 8
    with pytest.raises(ReservationStateError):
        service.release(reservation.id)


def test_reservation_holds_stock_until_just_before_expiry(service, clock):
    service.reserve("WIDGET", 5)
    clock.advance(minutes=14, seconds=59)
    assert service.available("WIDGET") == 5


def test_reservation_frees_stock_when_ttl_elapses(service, clock):
    service.reserve("WIDGET", 5)
    clock.advance(minutes=15)
    assert service.available("WIDGET") == 10


def test_release_after_expiry_does_not_add_stock(service, clock, store):
    reservation = service.reserve("WIDGET", 5)
    clock.advance(minutes=20)
    assert service.release(reservation.id) == 0
    assert service.available("WIDGET") == 10
    assert store.get_reservation(reservation.id).status is ReservationStatus.EXPIRED


def test_partial_release(service, store):
    reservation = service.reserve("WIDGET", 5)
    assert service.release(reservation.id, quantity=2) == 2
    assert service.available("WIDGET") == 7
    assert store.get_reservation(reservation.id).quantity == 3
