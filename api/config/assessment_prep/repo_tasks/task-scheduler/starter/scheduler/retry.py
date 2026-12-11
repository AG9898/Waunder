"""The decision of what to do with a job whose handler raised."""

from __future__ import annotations

from scheduler.errors import PermanentJobError
from scheduler.models import Job


class RetryPolicy:
    """Retry transient failures until the job has used up ``max_attempts``.

    ``max_attempts`` is the total number of times the handler may be called, first run
    included: ``max_attempts=3`` means one run plus at most two retries.
    """

    def should_retry(self, job: Job, error: BaseException) -> bool:
        if isinstance(error, PermanentJobError):
            return False
        return job.attempts <= job.max_attempts
