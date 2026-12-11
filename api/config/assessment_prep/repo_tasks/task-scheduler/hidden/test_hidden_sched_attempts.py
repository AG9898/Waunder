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


def _drain(clock, s, rounds=20):
    for _ in range(rounds):
        s.run_until_idle()
        due = s.next_due_at()
        if due is None:
            return
        clock.set(due)


def test_b3_dead_letter_after_exactly_max_attempts():
    clock, s = make()
    h = Recorder(fail_times=10**9)
    s.register("work", h)
    job = s.submit("work", "p", max_attempts=3)
    _drain(clock, s)
    assert len(h.calls) == 3
    status = s.status(job)
    assert (status["state"], status["attempts"], status["max_attempts"]) == ("dead", 3, 3)
    assert [(d.job_id, d.attempts) for d in s.dead_letters] == [(job, 3)]


def test_b3_single_attempt_means_no_retry():
    clock, s = make()
    h = Recorder(fail_times=1)
    s.register("work", h)
    job = s.submit("work", max_attempts=1)
    s.run_until_idle()
    assert s.status(job)["state"] == "dead"
    assert s.next_due_at() is None
    assert s.pending_count() == 0
    _drain(clock, s)
    assert len(h.calls) == 1


def test_b3_success_would_have_come_one_attempt_too_late():
    clock, s = make()
    h = Recorder(fail_times=3)
    s.register("work", h)
    job = s.submit("work", max_attempts=3)
    _drain(clock, s)
    assert s.status(job)["state"] == "dead"
    assert len(h.calls) == 3


def test_b3_last_error_is_kept_on_dead_letter():
    clock, s = make()
    s.register("work", Recorder(fail_times=10**9))
    s.submit("work", max_attempts=2)
    _drain(clock, s)
    assert [d.error for d in s.dead_letters] == ["RuntimeError: transient failure #2"]
