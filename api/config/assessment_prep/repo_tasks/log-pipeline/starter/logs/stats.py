"""Small numeric helpers used by the aggregator."""

from __future__ import annotations

import math
from collections.abc import Sequence


def percentile(sorted_values: Sequence[float], pct: float) -> float:
    """Nearest-rank percentile.

    *sorted_values* must already be sorted in ascending order. The result is the value at
    rank ``ceil(pct / 100 * n)`` (1-based), so it is always one of the observed values:
    the p95 of 20 values is the 19th smallest, and the p95 of one value is that value.
    """
    if not sorted_values:
        raise ValueError("percentile of an empty sequence")
    if not 0 < pct <= 100:
        raise ValueError(f"pct must be in (0, 100], got {pct}")
    # Integer arithmetic first: 0.95 * 20 is not exactly 19.0 in floating point.
    rank = math.ceil(pct * len(sorted_values) / 100)
    return sorted_values[rank - 1]


def error_rate(errors: int, total: int) -> float:
    """Fraction of requests that failed, rounded to four decimal places."""
    if total == 0:
        return 0.0
    return round(errors / total, 4)
