"""Time sources.

Nothing in the package calls ``datetime.now()`` directly: every component takes a :class:`Clock`,
so tests can drive time deterministically with :class:`ManualClock`. All datetimes handled by the
package are timezone-aware UTC.
"""

from __future__ import annotations

from datetime import datetime, timedelta, timezone
from typing import Protocol


class Clock(Protocol):
    def now(self) -> datetime:
        """The current time as an aware UTC datetime."""
        ...


class SystemClock:
    """The real wall clock."""

    def now(self) -> datetime:
        return datetime.now(timezone.utc)


class ManualClock:
    """A clock that only moves when told to."""

    def __init__(self, start: datetime) -> None:
        self._now = ensure_utc(start)

    def now(self) -> datetime:
        return self._now

    def advance(self, **delta: float) -> datetime:
        """Move forward by a ``timedelta(**delta)``, e.g. ``advance(minutes=5)``."""
        step = timedelta(**delta)
        if step < timedelta(0):
            raise ValueError("a clock cannot move backwards")
        self._now += step
        return self._now

    def set(self, moment: datetime) -> None:
        self._now = ensure_utc(moment)


def ensure_utc(moment: datetime) -> datetime:
    """Return ``moment`` as an aware UTC datetime.

    A naive datetime is taken to already be in UTC (that is the convention for every timestamp
    our schedulers and upstream services send without an offset). An aware datetime is converted,
    so ``10:00-08:00`` becomes ``18:00+00:00``.
    """
    if moment.tzinfo is None or moment.tzinfo.utcoffset(moment) is None:
        return moment.replace(tzinfo=timezone.utc)
    return moment.astimezone(timezone.utc)
