"""The delivery estimator.

Pipeline for :meth:`DeliveryEstimator.estimate`:

1. Convert ``placed_at`` to the warehouse's local time. Orders at or after the warehouse
   cutoff are processed on the next calendar day (the *order day*).
2. The processing day is the first business day on or after the order day (warehouse
   region's holidays).
3. Ship date = processing day + the warehouse's handling days, in business days of the
   warehouse's region.
4. Delivery date = ship date + the carrier service's transit days, in business days of the
   destination region.
"""
from __future__ import annotations

from datetime import date, timedelta

from delivery.business_days import add_business_days
from delivery.cache import EstimateCache
from delivery.catalog import Catalog
from delivery.config import WarehouseConfig
from delivery.models import Estimate, Order, QuoteKey
from delivery.timeutils import to_local, zone_for


class DeliveryEstimator:
    def __init__(self, catalog: Catalog | None = None, cache: EstimateCache | None = None) -> None:
        self.catalog = catalog or Catalog()
        self.cache = cache if cache is not None else EstimateCache()

    def order_day(self, order: Order) -> date:
        """The local calendar day on which the warehouse starts work on ``order``."""
        warehouse = self.catalog.warehouse(order.warehouse_id)
        zone = zone_for(self.catalog.region(warehouse.region))
        local = to_local(order.placed_at, zone)
        day = local.date()
        if local.time() >= warehouse.cutoff:
            day += timedelta(days=1)
        return day

    def estimate(self, order: Order) -> Estimate:
        """Promised ship and delivery dates for ``order``."""
        warehouse = self.catalog.warehouse(order.warehouse_id)
        transit = self.catalog.transit(order.carrier, order.service)
        destination = self.catalog.region(order.destination_region)

        quote = QuoteKey(
            warehouse_id=warehouse.warehouse_id,
            carrier=order.carrier,
            service=order.service,
            destination_region=destination.code,
            order_day=self.order_day(order),
        )
        cached = self.cache.get(quote)
        if cached is not None:
            ship, delivery = cached
            return Estimate(order.order_id, ship, delivery, destination.code, from_cache=True)

        ship = self._ship_date(quote.order_day, warehouse)
        delivery = add_business_days(ship, transit, destination.holidays)
        self.cache.put(quote, (ship, delivery))
        return Estimate(order.order_id, ship, delivery, destination.code)

    def reestimate(self, order: Order, handed_over_on: date) -> Estimate:
        """Updated promise once the parcel has actually been handed to the carrier.

        The warehouse may hand parcels over on any day, including weekends; carrier transit
        days are counted from the handover date. Never cached: it is called once per parcel.
        """
        transit = self.catalog.transit(order.carrier, order.service)
        destination = self.catalog.region(order.destination_region)
        delivery = add_business_days(handed_over_on, transit, destination.holidays)
        return Estimate(order.order_id, handed_over_on, delivery, destination.code)

    def _ship_date(self, order_day: date, warehouse: WarehouseConfig) -> date:
        holidays = self.catalog.region(warehouse.region).holidays
        processing_day = add_business_days(order_day, 0, holidays)
        return add_business_days(processing_day, warehouse.handling_days, holidays)
