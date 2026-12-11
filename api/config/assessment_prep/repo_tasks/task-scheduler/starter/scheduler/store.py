"""Job and dead-letter bookkeeping."""

from __future__ import annotations

from collections.abc import Iterator

from scheduler.errors import DuplicateJobError, UnknownJobError
from scheduler.models import DeadLetter, Job, JobState


class JobStore:
    """Every job the scheduler has accepted, by id, plus the dead-letter list."""

    def __init__(self) -> None:
        self._jobs: dict[str, Job] = {}
        self._dead_letters: list[DeadLetter] = []

    def add(self, job: Job) -> None:
        if job.id in self._jobs:
            raise DuplicateJobError(f"job id {job.id!r} already exists")
        self._jobs[job.id] = job

    def get(self, job_id: str) -> Job:
        try:
            return self._jobs[job_id]
        except KeyError:
            raise UnknownJobError(job_id) from None

    def __contains__(self, job_id: object) -> bool:
        return job_id in self._jobs

    def __iter__(self) -> Iterator[Job]:
        return iter(self._jobs.values())

    def in_state(self, *states: JobState) -> list[Job]:
        return [job for job in self._jobs.values() if job.state in states]

    def record_dead_letter(self, job: Job, failed_at: float) -> DeadLetter:
        letter = DeadLetter(
            job_id=job.id,
            name=job.name,
            payload=job.payload,
            attempts=job.attempts,
            error=job.last_error or "",
            failed_at=failed_at,
        )
        self._dead_letters.append(letter)
        return letter

    @property
    def dead_letters(self) -> list[DeadLetter]:
        return list(self._dead_letters)
