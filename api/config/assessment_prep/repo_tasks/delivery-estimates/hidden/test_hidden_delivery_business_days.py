from datetime import date, datetime, timezone

from delivery import DeliveryEstimator, Order
from delivery.api import handle_reestimate
from delivery.business_days import add_business_days
from delivery.config import REGIONS

US = REGIONS["us-east"].holidays


def test_b4_one_day_from_saturday_is_monday():
    assert add_business_days(date(2027, 2, 6), 1) == date(2027, 2, 8)


def test_b4_two_days_from_sunday_is_tuesday():
    assert add_business_days(date(2027, 2, 7), 2) == date(2027, 2, 9)


def test_b4_counting_from_a_holiday():
    assert add_business_days(date(2027, 1, 18), 1, US) == date(2027, 1, 19)


def test_b4_reestimate_from_weekend_handover():
    placed = datetime(2027, 2, 4, 12, tzinfo=timezone.utc)
    order = Order("h-5", "NYC-2", "swiftpost", "standard", "us-east", placed)
    est = DeliveryEstimator().reestimate(order, date(2027, 2, 6))
    assert (est.ship_date, est.delivery_date) == (date(2027, 2, 6), date(2027, 2, 9))


def test_b4_reestimate_api_sunday_handover():
    status, body = handle_reestimate(
        {
            "order_id": "h-6",
            "warehouse_id": "SEA-1",
            "carrier": "parcelco",
            "service": "ground",
            "destination_region": "us-west",
            "placed_at": "2027-02-11T12:00:00Z",
            "handed_over_on": "2027-02-14",
        },
        DeliveryEstimator(),
    )
    # Mon 15 Feb is a US holiday: Tue 16, Wed 17, Thu 18
    assert status == 200 and body["delivery_date"] == "2027-02-18"


def test_regression_zero_days_rolls_weekend_forward():
    assert add_business_days(date(2027, 2, 6), 0) == date(2027, 2, 8)
    assert add_business_days(date(2027, 2, 3), 0) == date(2027, 2, 3)
    assert add_business_days(date(2027, 1, 18), 0, US) == date(2027, 1, 19)


def test_regression_friday_plus_one_is_monday():
    assert add_business_days(date(2027, 2, 5), 1) == date(2027, 2, 8)


def test_regression_weekday_reestimate():
    placed = datetime(2027, 2, 1, 12, tzinfo=timezone.utc)
    order = Order("h-7", "NYC-2", "swiftpost", "standard", "us-east", placed)
    est = DeliveryEstimator().reestimate(order, date(2027, 2, 2))
    assert est.delivery_date == date(2027, 2, 4)
