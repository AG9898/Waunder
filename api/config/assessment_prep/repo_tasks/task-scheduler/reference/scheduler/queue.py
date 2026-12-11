"""Ready and delayed job queues."""

from __future__ import annotations

import heapq
import itertools

from scheduler.models import Job


class JobQueue:
    """Two heaps: jobs ready to run, ordered by priority, and jobs waiting for a time.

    Higher ``priority`` runs first. Among ready jobs of equal priority, the one that was
    queued first runs first.
    """

    def __init__(self) -> None:
        self._ready: list[tuple[int, int, Job]] = []
        self._delayed: list[tuple[float, int, Job]] = []
        # Monotonic sequence number: the FIFO tie-breaker, and it keeps tuple comparison
        # from ever reaching the Job objects.
        self._seq = itertools.count()

    def push(self, job: Job) -> None:
        """Make *job* ready to run."""
        heapq.heappush(self._ready, (-job.priority, next(self._seq), job))

    def push_at(self, job: Job, run_at: float) -> None:
        """Hold *job* until the clock reaches *run_at*."""
        heapq.heappush(self._delayed, (run_at, next(self._seq), job))

    def promote_due(self, now: float) -> list[Job]:
        """Move every delayed job whose time has come into the ready heap, earliest first."""
        moved = []
        while self._delayed and self._delayed[0][0] <= now:
            _, _, job = heapq.heappop(self._delayed)
            self.push(job)
            moved.append(job)
        return moved

    def pop(self) -> Job | None:
        """Remove and return the next ready job, or ``None``."""
        if not self._ready:
            return None
        return heapq.heappop(self._ready)[-1]

    def discard(self, job_id: str) -> bool:
        """Remove *job_id* from whichever heap holds it. Returns whether it was queued."""
        found = False
        for heap in (self._ready, self._delayed):
            kept = [entry for entry in heap if entry[-1].id != job_id]
            if len(kept) != len(heap):
                found = True
                heap[:] = kept
                heapq.heapify(heap)
        return found

    def next_due_at(self) -> float | None:
        return self._delayed[0][0] if self._delayed else None

    def ready_count(self) -> int:
        return len(self._ready)

    def delayed_count(self) -> int:
        return len(self._delayed)
