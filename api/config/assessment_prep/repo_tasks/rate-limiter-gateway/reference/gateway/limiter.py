"""Sliding-window-log rate limiting.

For each client we keep the timestamps of its accepted requests. A request at time ``now`` is
allowed when fewer than ``plan.limit`` accepted requests fall inside the window
``(now - window, now]``. A timestamp exactly one window old has therefore expired.
Rejected requests are not recorded, so a client that keeps retrying while limited does not
extend its own lockout.
"""
from __future__ import annotations

from gateway.clock import Clock
from gateway.config import Plan
from gateway.models import Decision
from gateway.store import InMemoryStore


class SlidingWindowLimiter:
    """Decides whether a client may make a request right now."""

    def __init__(self, store: InMemoryStore, clock: Clock) -> None:
        self.store = store
        self.clock = clock

    def check(self, client_id: str, plan: Plan) -> Decision:
        """Evaluate (and, if allowed, record) one request for ``client_id``."""
        now = self.clock.now_ms()
        window_ms = plan.window_seconds * 1000
        self.store.prune(client_id, now - window_ms)
        recent = self.store.timestamps(client_id)

        if len(recent) >= plan.limit:
            # The client becomes eligible again when the oldest request in the window expires.
            oldest = recent[0]
            retry_after = (oldest + window_ms - now) / 1000
            return Decision(allowed=False, remaining=0, retry_after=retry_after)

        self.store.record(client_id, now)
        return Decision(allowed=True, remaining=plan.limit - len(recent) - 1)

    def remaining(self, client_id: str, plan: Plan) -> int:
        """How many requests ``client_id`` could make right now, without recording one."""
        now = self.clock.now_ms()
        window_ms = plan.window_seconds * 1000
        self.store.prune(client_id, now - window_ms)
        return max(0, plan.limit - len(self.store.timestamps(client_id)))
