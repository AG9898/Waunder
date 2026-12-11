from datetime import date, datetime, timedelta, timezone

from delivery import DeliveryEstimator, Order
from delivery.config import REGIONS
from delivery.timeutils import to_local, zone_for


def _order(utc, warehouse, dest, carrier="swiftpost", service="standard"):
    placed = datetime.fromisoformat(utc).replace(tzinfo=timezone.utc)
    return Order("h-1", warehouse, carrier, service, dest, placed)


def test_b1_to_local_keeps_the_same_instant():
    moment = datetime(2027, 2, 2, 21, 30, tzinfo=timezone.utc)
    local = to_local(moment, zone_for(REGIONS["us-west"]))
    assert local == moment
    assert (local.hour, local.minute) == (13, 30)


def test_b1_same_day_warehouse_before_local_cutoff():
    # LAX-X cutoff 11:00; 18:30 UTC is 10:30 in Los Angeles
    est = DeliveryEstimator().estimate(_order("2027-02-02T18:30:00", "LAX-X", "us-west"))
    assert est.ship_date == date(2027, 2, 2)


def test_b1_positive_offset_after_local_cutoff():
    # BLR-1 cutoff 14:00; 09:00 UTC is 14:30 in Bangalore
    estimator = DeliveryEstimator()
    order = _order("2027-02-02T09:00:00", "BLR-1", "ap-south")
    assert estimator.order_day(order) == date(2027, 2, 3)
    est = estimator.estimate(order)
    assert (est.ship_date, est.delivery_date) == (date(2027, 2, 4), date(2027, 2, 8))


def test_b1_exactly_at_local_cutoff_counts_as_after():
    # FRA-1 cutoff 13:00; 12:00 UTC is 13:00 in Frankfurt; 2 handling days
    est = DeliveryEstimator().estimate(_order("2027-02-02T12:00:00", "FRA-1", "eu-central"))
    assert est.ship_date == date(2027, 2, 5)


def test_regression_zone_offset_in_winter():
    zone = zone_for(REGIONS["us-west"])
    assert datetime(2027, 2, 2, 12, tzinfo=zone).utcoffset() == timedelta(hours=-8)
    zone = zone_for(REGIONS["ap-south"])
    assert datetime(2027, 2, 2, 12, tzinfo=zone).utcoffset() == timedelta(hours=5, minutes=30)


def test_regression_naive_timestamp_rejected():
    import pytest

    naive = Order("h-2", "NYC-2", "swiftpost", "standard", "us-east", datetime(2027, 2, 2, 12))
    with pytest.raises(ValueError):
        DeliveryEstimator().estimate(naive)
