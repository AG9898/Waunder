# jobrunner

An in-process job scheduler: handlers are registered by name, jobs are submitted with a
priority, and the scheduler runs them one at a time, retrying failures with exponential
backoff until they succeed or run out of attempts.

There are no threads and no sleeping. The caller drives execution with `run_once()` /
`run_until_idle()`, and time comes from an injected clock (`FakeClock` in tests).

## Semantics

* **Ordering.** Higher `priority` runs first. Among ready jobs with equal priority, the job
  that was queued first runs first (FIFO).
* **Attempts.** `max_attempts` is the total number of times the handler may be called,
  including the first run. `max_attempts=1` means no retries.
* **Retries.** When a handler raises, the job waits `BackoffPolicy.delay_for(attempts)`
  seconds and is then ready again, with its original priority. Delays are
  `base_delay * multiplier ** (n - 1)` capped at `max_delay`; defaults 1 s, x2, 60 s.
* **Dead letters.** A job that fails on its last allowed attempt, or raises
  `PermanentJobError`, is moved to `scheduler.dead_letters` and never runs again.
* **Status.** `status(job_id)` returns a dict with `id`, `name`, `state`, `priority`,
  `attempts`, `max_attempts`, `next_run_at`, `last_error`, `result`. States are `pending`,
  `retry_wait`, `running`, `succeeded`, `dead`.

```python
from scheduler import FakeClock, Scheduler

clock = FakeClock()
s = Scheduler(clock)
s.register("email", send_email)
s.submit("email", {"to": "a@example.com"}, priority=5)
s.run_until_idle()
clock.advance(2)
s.run_until_idle()
```

## Layout

| Module | Purpose |
|---|---|
| `scheduler/scheduler.py` | the `Scheduler` service |
| `scheduler/queue.py` | ready / delayed heaps |
| `scheduler/backoff.py` | retry delay policy |
| `scheduler/retry.py` | retry-or-give-up decision |
| `scheduler/store.py` | job records and dead letters |
| `scheduler/models.py` | `Job`, `JobState`, `DeadLetter` |
| `scheduler/clock.py`, `ids.py`, `errors.py` | support code |
| `scheduler/cli.py` | script-driven simulator |
