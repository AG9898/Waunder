"""Time sources for the gateway.

The limiter never reads the system time directly; it is handed a clock so that tests and the
traffic-replay tool can drive time explicitly. All clocks report integer milliseconds, which
keeps window arithmetic exact (no float drift after millions of requests).
"""
from __future__ import annotations

import time
from typing import Protocol


class Clock(Protocol):
    """Anything that can report a monotonically non-decreasing time in milliseconds."""

    def now_ms(self) -> int:  # pragma: no cover - protocol
        ...


class SystemClock:
    """Production clock backed by ``time.monotonic``.

    Monotonic rather than wall-clock time so that NTP adjustments can never make a window
    appear to run backwards.
    """

    def now_ms(self) -> int:
        return int(time.monotonic() * 1000)


class ManualClock:
    """A clock that only moves when told to."""

    def __init__(self, start_ms: int = 1_000_000) -> None:
        self._now = start_ms

    def now_ms(self) -> int:
        return self._now

    def advance(self, seconds: float = 0.0, ms: int = 0) -> None:
        """Move time forward by ``seconds`` plus ``ms`` milliseconds."""
        delta = int(round(seconds * 1000)) + ms
        if delta < 0:
            raise ValueError("ManualClock cannot go backwards")
        self._now += delta
