from datetime import date


def test_weekday_order_before_cutoff(estimator, make_order):
    # Tue 2 Feb, 07:00 in New York: processed Tue, ships Wed, 2 transit days -> Fri
    est = estimator.estimate(make_order("2027-02-02T12:00:00"))
    assert (est.ship_date, est.delivery_date) == (date(2027, 2, 3), date(2027, 2, 5))


def test_order_after_cutoff_ships_a_day_later(estimator, make_order):
    # Tue 2 Feb, 16:30 in New York (cutoff 15:00): processed Wed, ships Thu
    est = estimator.estimate(make_order("2027-02-02T21:30:00"))
    assert est.ship_date == date(2027, 2, 4)


def test_afternoon_order_in_seattle_before_cutoff(estimator, make_order):
    # Tue 2 Feb, 13:30 in Seattle (cutoff 14:00): still processed Tuesday, ships Wednesday
    est = estimator.estimate(make_order("2027-02-02T21:30:00", warehouse="SEA-1", dest="us-west"))
    assert est.ship_date == date(2027, 2, 3)


def test_transit_skips_destination_holiday(estimator, make_order):
    # Thu 11 Feb (Seattle 04:00): ships Fri 12; transit skips the weekend and Mon 15 Feb
    est = estimator.estimate(make_order("2027-02-11T12:00:00", warehouse="SEA-1", dest="us-west"))
    assert est.delivery_date == date(2027, 2, 17)


def test_handling_skips_warehouse_holiday(estimator, make_order):
    # Fri 15 Jan (Seattle 04:00): Mon 18 Jan is a US holiday, so it ships Tue 19
    est = estimator.estimate(make_order("2027-01-15T12:00:00", warehouse="SEA-1", dest="us-west"))
    assert est.ship_date == date(2027, 1, 19)
