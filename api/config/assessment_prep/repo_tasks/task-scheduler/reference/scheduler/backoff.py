"""Retry delay policy."""

from __future__ import annotations

import math
from dataclasses import dataclass


@dataclass(frozen=True)
class BackoffPolicy:
    """Exponential backoff without jitter.

    The delay before retry number *n* (i.e. after the *n*-th failed attempt) is
    ``base_delay * multiplier ** (n - 1)``, but never more than ``max_delay``.
    With the defaults that is 1, 2, 4, 8, 16, 32, 60, 60, ... seconds.
    """

    base_delay: float = 1.0
    multiplier: float = 2.0
    max_delay: float = 60.0

    def __post_init__(self) -> None:
        if self.base_delay <= 0:
            raise ValueError("base_delay must be positive")
        if self.multiplier < 1:
            raise ValueError("multiplier must be >= 1")
        if self.max_delay < self.base_delay:
            raise ValueError("max_delay must be >= base_delay")

    def delay_for(self, failed_attempts: int) -> float:
        """Seconds to wait after the job has failed *failed_attempts* times (>= 1)."""
        if failed_attempts < 1:
            raise ValueError("failed_attempts must be >= 1")
        # Clamp the exponent rather than the result so a job that has failed thousands of
        # times does not compute a float that overflows.
        exponent = min(failed_attempts - 1, self._max_exponent())
        return min(self.base_delay * self.multiplier ** exponent, self.max_delay)

    def _max_exponent(self) -> int:
        """An exponent at or past which the uncapped delay is >= max_delay."""
        if self.multiplier == 1:
            return 0
        return int(math.log(self.max_delay / self.base_delay, self.multiplier)) + 1
