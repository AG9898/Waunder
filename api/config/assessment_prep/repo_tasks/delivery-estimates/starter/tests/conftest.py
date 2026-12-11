from datetime import datetime, timezone

import pytest

from delivery import DeliveryEstimator, Order


@pytest.fixture
def estimator():
    return DeliveryEstimator()


@pytest.fixture
def make_order():
    def _make(placed_at_utc, warehouse="NYC-2", carrier="swiftpost", service="standard", dest="us-east", order_id="o-1"):
        placed = datetime.fromisoformat(placed_at_utc).replace(tzinfo=timezone.utc)
        return Order(order_id, warehouse, carrier, service, dest, placed)

    return _make
