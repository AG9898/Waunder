"""The scheduler service: submit jobs, run them, retry failures, dead-letter the rest."""

from __future__ import annotations

import logging
from collections.abc import Callable
from typing import Any

from scheduler.backoff import BackoffPolicy
from scheduler.clock import Clock
from scheduler.errors import UnknownHandlerError
from scheduler.ids import IdGenerator
from scheduler.models import DeadLetter, Job, JobState
from scheduler.queue import JobQueue
from scheduler.retry import RetryPolicy
from scheduler.store import JobStore

log = logging.getLogger(__name__)

Handler = Callable[[Any], Any]


class Scheduler:
    """Runs registered handlers for submitted jobs, one job per :meth:`run_once` call.

    Nothing runs in the background: the caller decides when to run jobs and, through the
    injected clock, when time passes.
    """

    def __init__(
        self,
        clock: Clock,
        *,
        backoff: BackoffPolicy | None = None,
        retry_policy: RetryPolicy | None = None,
    ) -> None:
        self._clock = clock
        self._backoff = backoff or BackoffPolicy()
        self._retry = retry_policy or RetryPolicy()
        self._handlers: dict[str, Handler] = {}
        self._queue = JobQueue()
        self._store = JobStore()
        self._ids = IdGenerator()

    # -- configuration -------------------------------------------------------------------

    def register(self, name: str, handler: Handler) -> None:
        """Register (or replace) the handler that runs jobs called *name*."""
        self._handlers[name] = handler

    # -- submitting ----------------------------------------------------------------------

    def submit(
        self,
        name: str,
        payload: Any = None,
        *,
        priority: int = 0,
        max_attempts: int = 3,
        job_id: str | None = None,
    ) -> str:
        """Queue a job and return its id. Higher *priority* runs first."""
        if name not in self._handlers:
            raise UnknownHandlerError(name)
        if max_attempts < 1:
            raise ValueError("max_attempts must be >= 1")
        job = Job(
            id=job_id if job_id is not None else self._ids.next(),
            name=name,
            payload=payload,
            priority=priority,
            max_attempts=max_attempts,
            submitted_at=self._clock.now(),
        )
        self._store.add(job)
        self._queue.push(job)
        job.history.append(f"submitted@{job.submitted_at}")
        return job.id

    # -- running -------------------------------------------------------------------------

    def run_once(self) -> str | None:
        """Run the next ready job, if any, and return its id."""
        for job in self._queue.promote_due(self._clock.now()):
            job.state = JobState.PENDING
        job = self._queue.pop()
        if job is None:
            return None
        self._execute(job)
        return job.id

    def run_until_idle(self, max_steps: int = 10_000) -> list[str]:
        """Run ready jobs until none is ready at the current time. Does not advance time."""
        ran: list[str] = []
        for _ in range(max_steps):
            job_id = self.run_once()
            if job_id is None:
                break
            ran.append(job_id)
        return ran

    def _execute(self, job: Job) -> None:
        handler = self._handlers[job.name]
        job.state = JobState.RUNNING
        job.next_run_at = None
        job.attempts += 1
        try:
            result = handler(job.payload)
        except Exception as exc:  # noqa: BLE001 - any handler failure is a job failure
            self._handle_failure(job, exc)
        else:
            job.state = JobState.SUCCEEDED
            job.result = result
            job.history.append(f"succeeded@{self._clock.now()}")

    def _handle_failure(self, job: Job, error: Exception) -> None:
        now = self._clock.now()
        job.last_error = f"{type(error).__name__}: {error}"
        job.history.append(f"failed@{now}")
        if self._retry.should_retry(job, error):
            job.state = JobState.RETRY_WAIT
            job.next_run_at = now + self._backoff.delay_for(job.attempts)
            self._queue.push_at(job, job.next_run_at)
            log.info("job %s failed (attempt %d), retrying at %s", job.id, job.attempts, job.next_run_at)
        else:
            job.state = JobState.DEAD
            self._store.record_dead_letter(job, now)
            log.warning("job %s dead-lettered after %d attempts", job.id, job.attempts)

    # -- management ----------------------------------------------------------------------

    def cancel(self, job_id: str) -> bool:
        """Cancel a job that is pending or waiting for a retry.

        Returns ``True`` if the job was cancelled, ``False`` if it had already finished
        (succeeded, dead or cancelled). Raises ``UnknownJobError`` for an unknown id.
        """
        job = self._store.get(job_id)
        if job.state not in (JobState.PENDING, JobState.RETRY_WAIT):
            return False
        self._queue.discard(job.id)
        job.state = JobState.CANCELLED
        job.next_run_at = None
        job.history.append(f"cancelled@{self._clock.now()}")
        return True

    # -- inspection ----------------------------------------------------------------------

    def status(self, job_id: str) -> dict[str, Any]:
        """A snapshot of one job. Raises ``UnknownJobError`` for an id never submitted."""
        return self._store.get(job_id).to_status()

    def pending_count(self) -> int:
        """Jobs that will still run: ready now or waiting for a retry."""
        return len(self._store.in_state(JobState.PENDING, JobState.RETRY_WAIT))

    def next_due_at(self) -> float | None:
        """When the earliest waiting retry becomes ready, or ``None``."""
        return self._queue.next_due_at()

    @property
    def dead_letters(self) -> list[DeadLetter]:
        return self._store.dead_letters
