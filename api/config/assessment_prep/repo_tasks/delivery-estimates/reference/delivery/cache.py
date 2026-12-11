"""A small LRU cache of computed (ship_date, delivery_date) pairs.

Checkout calls the estimator for every cart render, and most carts in a given hour share the
same warehouse, carrier and processing day, so the hit rate is high.
"""
from __future__ import annotations

from collections import OrderedDict
from datetime import date
from typing import Hashable

from delivery.models import QuoteKey

CachedDates = tuple[date, date]


class EstimateCache:
    """Least-recently-used cache with hit/miss counters."""

    def __init__(self, max_entries: int = 1024) -> None:
        if max_entries < 1:
            raise ValueError("max_entries must be positive")
        self.max_entries = max_entries
        self._entries: OrderedDict[Hashable, CachedDates] = OrderedDict()
        self.hits = 0
        self.misses = 0

    @staticmethod
    def key_for(quote: QuoteKey) -> Hashable:
        """The cache key for a quote."""
        return (
            quote.warehouse_id,
            quote.carrier.lower(),
            quote.service.lower(),
            quote.destination_region,
            quote.order_day,
        )

    def get(self, quote: QuoteKey) -> CachedDates | None:
        key = self.key_for(quote)
        entry = self._entries.get(key)
        if entry is None:
            self.misses += 1
            return None
        self._entries.move_to_end(key)
        self.hits += 1
        return entry

    def put(self, quote: QuoteKey, dates: CachedDates) -> None:
        key = self.key_for(quote)
        self._entries[key] = dates
        self._entries.move_to_end(key)
        while len(self._entries) > self.max_entries:
            self._entries.popitem(last=False)

    def __len__(self) -> int:
        return len(self._entries)

    def clear(self) -> None:
        self._entries.clear()
        self.hits = self.misses = 0
