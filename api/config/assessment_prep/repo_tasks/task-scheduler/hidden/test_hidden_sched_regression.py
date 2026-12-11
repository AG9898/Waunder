from scheduler import BackoffPolicy, FakeClock, PermanentJobError, Scheduler, UnknownHandlerError, UnknownJobError


class Recorder:
    def __init__(self, fail_times=0):
        self.calls = []
        self.fail_times = fail_times

    def __call__(self, payload):
        self.calls.append(payload)
        if len(self.calls) <= self.fail_times:
            raise RuntimeError(f"transient failure #{len(self.calls)}")
        return "ok"


def make(**kw):
    clock = FakeClock()
    return clock, Scheduler(clock, **kw)

import pytest


def test_regression_priority_beats_fifo():
    _, s = make()
    h = Recorder()
    s.register("work", h)
    s.submit("work", "first-low", priority=0)
    s.submit("work", "second-high", priority=3)
    s.run_until_idle()
    assert h.calls == ["second-high", "first-low"]


def test_regression_retry_keeps_its_priority():
    clock, s = make()
    urgent = Recorder(fail_times=1)
    routine = Recorder()
    s.register("urgent", urgent)
    s.register("routine", routine)
    hot = s.submit("urgent", priority=10)
    s.run_until_idle()
    cold = s.submit("routine", priority=1)
    clock.advance(1)
    assert s.run_once() == hot
    assert s.run_once() == cold


def test_regression_retry_not_before_due():
    clock, s = make()
    h = Recorder(fail_times=1)
    s.register("work", h)
    job = s.submit("work")
    s.run_until_idle()
    clock.advance(0.5)
    assert s.run_until_idle() == []
    assert s.status(job)["state"] == "retry_wait"
    clock.advance(0.5)
    assert s.run_until_idle() == [job]


def test_regression_first_backoff_steps():
    policy = BackoffPolicy()
    assert [policy.delay_for(n) for n in (1, 2, 3, 4)] == [1, 2, 4, 8]


def test_regression_permanent_error_skips_retries():
    _, s = make()

    def handler(payload):
        raise PermanentJobError("nope")

    s.register("work", handler)
    job = s.submit("work", max_attempts=4)
    s.run_until_idle()
    status = s.status(job)
    assert (status["state"], status["attempts"]) == ("dead", 1)
    assert s.next_due_at() is None


def test_regression_flaky_job_succeeds_on_last_allowed_attempt():
    clock, s = make()
    h = Recorder(fail_times=2)
    s.register("work", h)
    job = s.submit("work", max_attempts=3)
    for _ in range(5):
        s.run_until_idle()
        clock.advance(10)
    assert s.status(job)["state"] == "succeeded"
    assert s.dead_letters == []


def test_regression_submit_validation_and_ids():
    _, s = make()
    s.register("work", Recorder())
    with pytest.raises(UnknownHandlerError):
        s.submit("missing")
    assert [s.submit("work") for _ in range(11)][-2:] == ["job-10", "job-11"]
    with pytest.raises(ValueError):
        s.submit("work", job_id="job-3")
    with pytest.raises(UnknownJobError):
        s.status("nope")


def test_regression_pending_count_tracks_waiting_jobs():
    clock, s = make()
    s.register("work", Recorder(fail_times=1))
    s.submit("work")
    s.submit("work", priority=2)
    assert s.pending_count() == 2
    s.run_once()
    assert s.pending_count() == 2
