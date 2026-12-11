from datetime import date, datetime, timezone

from delivery import DeliveryEstimator, Order
from delivery.cache import EstimateCache
from delivery.models import QuoteKey


def _order(dest, order_id="h-4", utc="2027-01-04T12:00:00"):
    placed = datetime.fromisoformat(utc).replace(tzinfo=timezone.utc)
    return Order(order_id, "NYC-2", "swiftpost", "standard", dest, placed)


def test_b3_second_destination_not_served_first_destinations_dates():
    estimator = DeliveryEstimator()
    us = estimator.estimate(_order("us-east"))
    eu = estimator.estimate(_order("eu-central"))
    assert us.delivery_date == date(2027, 1, 7)
    assert eu.delivery_date == date(2027, 1, 8)
    assert eu.from_cache is False


def test_b3_order_of_requests_does_not_matter():
    estimator = DeliveryEstimator()
    estimator.estimate(_order("eu-central"))
    assert estimator.estimate(_order("us-east")).delivery_date == date(2027, 1, 7)


def test_b3_cache_keys_differ_by_destination():
    a = QuoteKey("NYC-2", "swiftpost", "standard", "us-east", date(2027, 1, 4))
    b = QuoteKey("NYC-2", "swiftpost", "standard", "eu-central", date(2027, 1, 4))
    assert EstimateCache.key_for(a) != EstimateCache.key_for(b)


def test_regression_repeat_estimate_is_a_cache_hit():
    estimator = DeliveryEstimator()
    first = estimator.estimate(_order("us-east", "a"))
    second = estimator.estimate(_order("us-east", "b", utc="2027-01-04T13:00:00"))
    assert second.from_cache is True
    assert estimator.cache.hits == 1
    assert second.order_id == "b"
    assert (second.ship_date, second.delivery_date) == (first.ship_date, first.delivery_date)


def test_regression_cache_is_case_insensitive_on_carrier_and_service():
    estimator = DeliveryEstimator()
    estimator.estimate(_order("us-east"))
    placed = datetime(2027, 1, 4, 12, tzinfo=timezone.utc)
    again = estimator.estimate(Order("c", "NYC-2", "SwiftPost", "STANDARD", "us-east", placed))
    assert again.from_cache is True


def test_regression_lru_evicts_oldest():
    cache = EstimateCache(max_entries=2)
    keys = [QuoteKey("NYC-2", "swiftpost", "standard", "us-east", date(2027, 1, d)) for d in (4, 5, 6)]
    for k in keys:
        cache.put(k, (k.order_day, k.order_day))
    assert len(cache) == 2
    assert cache.get(keys[0]) is None
    assert cache.get(keys[2]) == (date(2027, 1, 6), date(2027, 1, 6))
