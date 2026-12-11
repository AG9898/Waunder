"""Business-day arithmetic.

A business day is a Monday-to-Friday date that is not in the supplied holiday calendar.
"""
from __future__ import annotations

from collections.abc import Collection
from datetime import date, timedelta

ONE_DAY = timedelta(days=1)


def is_business_day(day: date, holidays: Collection[date] = ()) -> bool:
    return day.weekday() < 5 and day not in holidays


def next_business_day(day: date, holidays: Collection[date] = ()) -> date:
    """The first business day strictly after ``day``."""
    day += ONE_DAY
    while not is_business_day(day, holidays):
        day += ONE_DAY
    return day


def add_business_days(start: date, days: int, holidays: Collection[date] = ()) -> date:
    """Count ``days`` business days forward from ``start``.

    The result is the ``days``-th business day *after* ``start``; ``start`` itself is never
    counted, whether or not it is a business day. So from Friday, 1 business day is Monday,
    and from Saturday, 1 business day is also Monday.

    ``days == 0`` means "the first business day on or after ``start``": a business day is
    returned unchanged, a weekend or holiday rolls forward.
    """
    if days < 0:
        raise ValueError("days must be non-negative")
    current = start
    # Nothing happens on a non-working day, so start counting from the next working one.
    while not is_business_day(current, holidays):
        current += ONE_DAY
    for _ in range(days):
        current = next_business_day(current, holidays)
    return current


def business_days_between(start: date, end: date, holidays: Collection[date] = ()) -> int:
    """Number of business days in ``(start, end]``. Used by the SLA report."""
    if end < start:
        raise ValueError("end before start")
    count = 0
    day = start
    while day < end:
        day += ONE_DAY
        if is_business_day(day, holidays):
            count += 1
    return count
