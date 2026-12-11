"""Static reference data: regions, warehouses and carriers.

Time zones
----------
Each region names an IANA zone and a fixed standard-time offset. The service prefers the IANA
zone, but some of our runtimes ship without tz data, so :func:`delivery.timeutils.zone_for`
falls back to the fixed offset. The fallback ignores daylight saving time; promise dates are
only off by one around the switch-over hour, which ops has accepted.

Holidays
--------
Holiday calendars are per region. A warehouse's handling days skip the holidays of the region
the warehouse is in; the carrier's transit days skip the holidays of the destination region.
"""
from __future__ import annotations

from dataclasses import dataclass
from datetime import date, time


@dataclass(frozen=True)
class RegionConfig:
    code: str
    iana_zone: str
    standard_offset_minutes: int
    holidays: frozenset[date]


@dataclass(frozen=True)
class WarehouseConfig:
    warehouse_id: str
    region: str
    handling_days: int
    cutoff: time  # local wall-clock time; orders at or after it are processed the next day


_US_FEDERAL_2027 = frozenset(
    {
        date(2027, 1, 1),
        date(2027, 1, 18),
        date(2027, 2, 15),
        date(2027, 5, 31),
        date(2027, 7, 5),
        date(2027, 9, 6),
        date(2027, 11, 25),
        date(2027, 12, 24),
    }
)

REGIONS: dict[str, RegionConfig] = {
    "us-west": RegionConfig("us-west", "America/Los_Angeles", -8 * 60, _US_FEDERAL_2027),
    "us-east": RegionConfig("us-east", "America/New_York", -5 * 60, _US_FEDERAL_2027),
    "eu-central": RegionConfig(
        "eu-central",
        "Europe/Berlin",
        60,
        frozenset({date(2027, 1, 1), date(2027, 1, 6), date(2027, 3, 26), date(2027, 3, 29)}),
    ),
    "ap-south": RegionConfig(
        "ap-south",
        "Asia/Kolkata",
        5 * 60 + 30,
        frozenset({date(2027, 1, 26), date(2027, 3, 22), date(2027, 8, 16)}),
    ),
}

WAREHOUSES: dict[str, WarehouseConfig] = {
    "SEA-1": WarehouseConfig("SEA-1", "us-west", handling_days=1, cutoff=time(14, 0)),
    "LAX-X": WarehouseConfig("LAX-X", "us-west", handling_days=0, cutoff=time(11, 0)),
    "NYC-2": WarehouseConfig("NYC-2", "us-east", handling_days=1, cutoff=time(15, 0)),
    "FRA-1": WarehouseConfig("FRA-1", "eu-central", handling_days=2, cutoff=time(13, 0)),
    "BLR-1": WarehouseConfig("BLR-1", "ap-south", handling_days=1, cutoff=time(14, 0)),
}

# (carrier, service level) -> transit time in business days
TRANSIT_DAYS: dict[tuple[str, str], int] = {
    ("parcelco", "ground"): 3,
    ("parcelco", "express"): 1,
    ("swiftpost", "standard"): 2,
    ("swiftpost", "overnight"): 1,
}
