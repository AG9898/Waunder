from datetime import date

from delivery.business_days import add_business_days, business_days_between, is_business_day


def test_weekends_are_not_business_days():
    assert is_business_day(date(2027, 2, 5))  # Friday
    assert not is_business_day(date(2027, 2, 6))  # Saturday


def test_add_within_a_week():
    assert add_business_days(date(2027, 2, 1), 3) == date(2027, 2, 4)  # Mon -> Thu


def test_add_across_a_weekend():
    assert add_business_days(date(2027, 2, 4), 2) == date(2027, 2, 8)  # Thu -> Mon


def test_add_skips_holidays():
    holidays = {date(2027, 2, 3)}
    assert add_business_days(date(2027, 2, 2), 1, holidays) == date(2027, 2, 4)


def test_between_counts_business_days():
    assert business_days_between(date(2027, 2, 5), date(2027, 2, 9)) == 2
