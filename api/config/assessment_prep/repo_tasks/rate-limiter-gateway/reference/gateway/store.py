"""In-memory storage of recent request timestamps, per client.

The store is deliberately dumb: it records timestamps and drops old ones when asked. All
quota logic lives in :mod:`gateway.limiter`. A Redis-backed store with the same interface is
used in the multi-node deployment.
"""
from __future__ import annotations

from collections.abc import Iterable


class InMemoryStore:
    """Per-client request logs kept in process memory.

    ``preload`` lets the gateway allocate logs for its configured clients up front, so the
    hot path for known clients never has to grow the dictionary.
    """

    def __init__(self, preload: Iterable[str] = ()) -> None:
        self._logs: dict[str, list[int]] = {client_id: [] for client_id in preload}

    def record(self, client_id: str, ts_ms: int) -> None:
        """Append a request timestamp for ``client_id``."""
        self._logs.setdefault(client_id, []).append(ts_ms)

    def prune(self, client_id: str, cutoff_ms: int) -> None:
        """Forget every timestamp at or before ``cutoff_ms``.

        Pruned in place so the list object a client owns is never swapped out from under it.
        """
        log = self._logs.get(client_id)
        if log:
            log[:] = [ts for ts in log if ts > cutoff_ms]

    def timestamps(self, client_id: str) -> list[int]:
        """A copy of the client's recorded timestamps, oldest first."""
        return list(self._logs.get(client_id, ()))

    def clients(self) -> list[str]:
        """Every client id the store currently holds a log for."""
        return sorted(self._logs)
