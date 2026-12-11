"""The job record and its lifecycle states."""

from __future__ import annotations

from dataclasses import dataclass, field
from enum import Enum
from typing import Any


class JobState(str, Enum):
    PENDING = "pending"        # ready to run now
    RETRY_WAIT = "retry_wait"  # failed, waiting for its backoff delay to pass
    RUNNING = "running"
    SUCCEEDED = "succeeded"
    DEAD = "dead"              # out of attempts, or failed permanently
    CANCELLED = "cancelled"    # withdrawn by the caller before it finished

    @property
    def is_terminal(self) -> bool:
        return self in (JobState.SUCCEEDED, JobState.DEAD, JobState.CANCELLED)


@dataclass
class Job:
    """A unit of work. ``attempts`` counts handler invocations so far."""

    id: str
    name: str
    payload: Any
    priority: int
    max_attempts: int
    submitted_at: float
    attempts: int = 0
    state: JobState = JobState.PENDING
    next_run_at: float | None = None
    last_error: str | None = None
    result: Any = None
    history: list[str] = field(default_factory=list)

    @property
    def remaining_attempts(self) -> int:
        return max(0, self.max_attempts - self.attempts)

    def to_status(self) -> dict[str, Any]:
        """The read-only view returned by ``Scheduler.status``."""
        return {
            "id": self.id,
            "name": self.name,
            "state": self.state.value,
            "priority": self.priority,
            "attempts": self.attempts,
            "max_attempts": self.max_attempts,
            "next_run_at": self.next_run_at,
            "last_error": self.last_error,
            "result": self.result,
        }


@dataclass(frozen=True)
class DeadLetter:
    """A record of a job the scheduler gave up on."""

    job_id: str
    name: str
    payload: Any
    attempts: int
    error: str
    failed_at: float
