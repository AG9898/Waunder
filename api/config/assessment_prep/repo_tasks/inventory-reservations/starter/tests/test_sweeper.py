from datetime import timedelta

from warehouse.jobs import handle_sweep_job
from warehouse.models import ReservationStatus


def test_sweeper_expires_lapsed_reservations(service, sweeper, clock, store):
    old = service.reserve("WIDGET", 2)
    clock.advance(minutes=10)
    fresh = service.reserve("WIDGET", 3)
    clock.advance(minutes=10)
    assert sweeper.sweep() == [old.id]
    assert store.get_reservation(old.id).status is ReservationStatus.EXPIRED
    assert store.get_reservation(fresh.id).status is ReservationStatus.ACTIVE
    assert store.get_item("WIDGET").reserved == 3


def test_sweep_with_explicit_time(service, sweeper, clock):
    reservation = service.reserve("GADGET", 1)
    assert sweeper.sweep(as_of=clock.now() + timedelta(hours=1)) == [reservation.id]


def test_sweep_job_handler(service, sweeper):
    reservation = service.reserve("GADGET", 2)
    response = handle_sweep_job({"as_of": "2026-03-01T11:00:00Z"}, sweeper)
    assert response == {"ok": True, "expired": [reservation.id], "count": 1}
