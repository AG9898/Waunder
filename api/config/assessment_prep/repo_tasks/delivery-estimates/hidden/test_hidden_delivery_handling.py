from datetime import date, datetime, timezone

from delivery import DeliveryEstimator, Order


def _order(utc, warehouse, dest, carrier="swiftpost", service="standard"):
    placed = datetime.fromisoformat(utc).replace(tzinfo=timezone.utc)
    return Order("h-3", warehouse, carrier, service, dest, placed)


def test_b2_multi_day_handling_spans_midweek_holiday():
    # FRA-1, Tue 5 Jan 10:00 local, 2 handling days; Wed 6 Jan is a holiday there
    est = DeliveryEstimator().estimate(_order("2027-01-05T09:00:00", "FRA-1", "eu-central", "parcelco", "express"))
    assert (est.ship_date, est.delivery_date) == (date(2027, 1, 8), date(2027, 1, 11))


def test_b2_same_day_warehouse_order_placed_on_holiday():
    # LAX-X (0 handling days), Mon 18 Jan 02:00 local: a US holiday
    est = DeliveryEstimator().estimate(_order("2027-01-18T10:00:00", "LAX-X", "us-west"))
    assert est.ship_date == date(2027, 1, 19)


def test_b2_handling_uses_warehouse_region_not_destination():
    # BLR-1, Mon 25 Jan 10:00 local; Tue 26 Jan is a holiday in ap-south only
    est = DeliveryEstimator().estimate(_order("2027-01-25T04:30:00", "BLR-1", "us-east"))
    assert (est.ship_date, est.delivery_date) == (date(2027, 1, 27), date(2027, 1, 29))


def test_b2_us_holiday_applies_even_when_shipping_abroad():
    # SEA-1, Fri 15 Jan 04:00 local; Mon 18 Jan is a US holiday but not in eu-central
    est = DeliveryEstimator().estimate(_order("2027-01-15T12:00:00", "SEA-1", "eu-central", "parcelco", "express"))
    assert (est.ship_date, est.delivery_date) == (date(2027, 1, 19), date(2027, 1, 20))


def test_regression_transit_skips_destination_holiday():
    # NYC-2, Thu 11 Feb 07:00 local: ships Fri 12; Mon 15 Feb is a US holiday
    est = DeliveryEstimator().estimate(_order("2027-02-11T12:00:00", "NYC-2", "us-west"))
    assert (est.ship_date, est.delivery_date) == (date(2027, 2, 12), date(2027, 2, 17))


def test_regression_unknown_warehouse_and_service():
    import pytest

    from delivery import UnknownCarrierService, UnknownWarehouse

    with pytest.raises(UnknownWarehouse):
        DeliveryEstimator().estimate(_order("2027-02-02T12:00:00", "ZZZ-9", "us-east"))
    with pytest.raises(UnknownCarrierService):
        DeliveryEstimator().estimate(_order("2027-02-02T12:00:00", "NYC-2", "us-east", "parcelco", "rocket"))
