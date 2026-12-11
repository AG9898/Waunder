"""Time-zone helpers.

``zoneinfo`` is used when the runtime has tz data; otherwise we fall back to the fixed
standard-time offsets from :mod:`delivery.config`.
"""
from __future__ import annotations

from datetime import datetime, timedelta, timezone, tzinfo

from delivery.config import RegionConfig

try:  # pragma: no cover - depends on the runtime
    from zoneinfo import ZoneInfo, ZoneInfoNotFoundError
except ImportError:  # pragma: no cover
    ZoneInfo = None  # type: ignore[assignment]
    ZoneInfoNotFoundError = Exception  # type: ignore[assignment,misc]

_ZONE_CACHE: dict[str, tzinfo] = {}


def zone_for(region: RegionConfig) -> tzinfo:
    """The time zone for ``region``: IANA if available, else its fixed standard offset."""
    cached = _ZONE_CACHE.get(region.code)
    if cached is not None:
        return cached
    zone: tzinfo | None = None
    if ZoneInfo is not None:
        try:
            zone = ZoneInfo(region.iana_zone)
        except (ZoneInfoNotFoundError, ValueError, OSError):
            zone = None
    if zone is None:
        zone = timezone(timedelta(minutes=region.standard_offset_minutes), region.code)
    _ZONE_CACHE[region.code] = zone
    return zone


def to_local(moment: datetime, zone: tzinfo) -> datetime:
    """Express the aware datetime ``moment`` as wall-clock time in ``zone``."""
    if moment.tzinfo is None or moment.utcoffset() is None:
        raise ValueError("naive datetime: placed_at must carry a timezone")
    return moment.replace(tzinfo=zone)


def parse_timestamp(text: str) -> datetime:
    """Parse an ISO-8601 timestamp from the order API. A trailing ``Z`` means UTC.

    Older order-service builds send ``...Z`` which ``fromisoformat`` only learned to accept
    in recent Python versions, so it is normalised explicitly.
    """
    text = text.strip()
    if text.endswith(("Z", "z")):
        text = text[:-1] + "+00:00"
    moment = datetime.fromisoformat(text)
    if moment.tzinfo is None:
        raise ValueError(f"timestamp {text!r} has no UTC offset")
    return moment
