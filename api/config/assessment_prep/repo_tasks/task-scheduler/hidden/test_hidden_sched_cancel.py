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


def test_b4_cancel_pending_job():
    _, s = make()
    h = Recorder()
    s.register("work", h)
    keep = s.submit("work", "keep")
    drop = s.submit("work", "drop")
    assert s.cancel(drop) is True
    assert s.status(drop)["state"] == "cancelled"
    assert s.pending_count() == 1
    assert s.run_until_idle() == [keep]
    assert h.calls == ["keep"]


def test_b4_cancel_job_waiting_for_retry():
    clock, s = make()
    h = Recorder(fail_times=1)
    s.register("work", h)
    job = s.submit("work")
    s.run_until_idle()
    assert s.cancel(job) is True
    status = s.status(job)
    assert (status["state"], status["next_run_at"]) == ("cancelled", None)
    assert s.next_due_at() is None
    clock.advance(100)
    assert s.run_until_idle() == []
    assert len(h.calls) == 1
    assert s.dead_letters == []


def test_b4_finished_jobs_cannot_be_cancelled():
    clock, s = make()
    s.register("ok", Recorder())
    s.register("bad", Recorder(fail_times=10**9))
    done = s.submit("ok")
    dead = s.submit("bad", max_attempts=1)
    s.run_until_idle()
    assert s.cancel(done) is False
    assert s.cancel(dead) is False
    assert s.status(done)["state"] == "succeeded"
    assert s.status(dead)["state"] == "dead"


def test_b4_second_cancel_returns_false():
    _, s = make()
    s.register("work", Recorder())
    job = s.submit("work")
    assert s.cancel(job) is True
    assert s.cancel(job) is False


def test_b4_unknown_id_raises():
    _, s = make()
    with pytest.raises(UnknownJobError):
        s.cancel("job-404")
