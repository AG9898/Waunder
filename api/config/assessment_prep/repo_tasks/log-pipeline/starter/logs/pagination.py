"""Generic page slicing used by the report layer."""

from __future__ import annotations

import math
from collections.abc import Sequence
from typing import TypeVar

T = TypeVar("T")


def total_pages(total: int, page_size: int) -> int:
    """Number of pages needed for *total* items; an empty result still has one page."""
    return max(1, math.ceil(total / page_size))


def paginate(items: Sequence[T], page: int, page_size: int) -> list[T]:
    """Return the items on 1-based *page*. A page past the end is empty."""
    if page < 1:
        raise ValueError("page must be >= 1")
    if page_size < 1:
        raise ValueError("page_size must be >= 1")
    start = (page - 1) * page_size
    return list(items[start : start + page_size])
