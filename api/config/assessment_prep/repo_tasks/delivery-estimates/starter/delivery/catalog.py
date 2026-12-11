"""Lookups over the static reference data, raising domain errors for unknown ids."""
from __future__ import annotations

from collections.abc import Mapping

from delivery import config
from delivery.config import RegionConfig, WarehouseConfig
from delivery.errors import UnknownCarrierService, UnknownRegion, UnknownWarehouse


class Catalog:
    """Read-only view of regions, warehouses and carrier transit times.

    Tests and the planning tool build catalogs with their own data; production uses the
    module-level tables in :mod:`delivery.config`.
    """

    def __init__(
        self,
        regions: Mapping[str, RegionConfig] | None = None,
        warehouses: Mapping[str, WarehouseConfig] | None = None,
        transit_days: Mapping[tuple[str, str], int] | None = None,
    ) -> None:
        self.regions = dict(config.REGIONS if regions is None else regions)
        self.warehouses = dict(config.WAREHOUSES if warehouses is None else warehouses)
        self.transit_days = dict(config.TRANSIT_DAYS if transit_days is None else transit_days)

    def region(self, code: str) -> RegionConfig:
        try:
            return self.regions[code]
        except KeyError:
            raise UnknownRegion(code) from None

    def warehouse(self, warehouse_id: str) -> WarehouseConfig:
        try:
            return self.warehouses[warehouse_id]
        except KeyError:
            raise UnknownWarehouse(warehouse_id) from None

    def transit(self, carrier: str, service: str) -> int:
        try:
            return self.transit_days[(carrier.lower(), service.lower())]
        except KeyError:
            raise UnknownCarrierService(f"{carrier}/{service}") from None
