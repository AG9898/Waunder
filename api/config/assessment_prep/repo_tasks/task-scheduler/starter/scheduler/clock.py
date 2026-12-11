"""Time sources. The scheduler never reads the wall clock directly, so tests can drive it."""

from __future__ import annotations

import time
from typing import Protocol


class Clock(Protocol):
    def now(self) -> float:
        """Seconds since an arbitrary fixed origin; must never go backwards."""
        ...


class SystemClock:
    """Real monotonic time, for production use."""

    def now(self) -> float:
        return time.monotonic()


class FakeClock:
    """A manually advanced clock for tests and simulations."""

    def __init__(self, start: float = 0.0) -> None:
        self._now = float(start)

    def now(self) -> float:
        return self._now

    def advance(self, seconds: float) -> None:
        if seconds < 0:
            raise ValueError("a clock cannot go backwards")
        self._now += seconds

    def set(self, value: float) -> None:
        if value < self._now:
            raise ValueError("a clock cannot go backwards")
        self._now = float(value)
