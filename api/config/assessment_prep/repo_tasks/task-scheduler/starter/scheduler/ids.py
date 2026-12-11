"""Job id generation."""

from __future__ import annotations

import itertools


class IdGenerator:
    """Hands out ``job-1``, ``job-2``, ... in submission order.

    Ids are opaque to callers: they are only ever compared for equality.
    """

    def __init__(self, prefix: str = "job") -> None:
        self._prefix = prefix
        self._counter = itertools.count(1)

    def next(self) -> str:
        return f"{self._prefix}-{next(self._counter)}"
