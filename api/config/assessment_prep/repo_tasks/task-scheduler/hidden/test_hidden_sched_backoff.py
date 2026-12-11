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


def test_b2_default_policy_is_capped():
    policy = BackoffPolicy()
    assert [policy.delay_for(n) for n in range(1, 10)] == [1, 2, 4, 8, 16, 32, 60, 60, 60]


def test_b2_cap_that_is_not_a_power_of_the_multiplier():
    policy = BackoffPolicy(base_delay=5, multiplier=3, max_delay=100)
    assert [policy.delay_for(n) for n in range(1, 7)] == [5, 15, 45, 100, 100, 100]


def test_b2_constant_backoff():
    policy = BackoffPolicy(base_delay=5, multiplier=1, max_delay=30)
    assert [policy.delay_for(n) for n in (1, 2, 50)] == [5, 5, 5]


def test_b2_many_failures_stay_at_the_cap():
    assert BackoffPolicy().delay_for(5000) == 60


def test_b2_scheduler_waits_no_longer_than_max_delay():
    clock, s = make(backoff=BackoffPolicy(base_delay=1, multiplier=2, max_delay=10))
    s.register("work", Recorder(fail_times=10**9))
    job = s.submit("work", max_attempts=8)
    gaps = []
    for _ in range(7):
        s.run_until_idle()
        status = s.status(job)
        gaps.append(status["next_run_at"] - clock.now())
        clock.set(status["next_run_at"])
    assert gaps == [1, 2, 4, 8, 10, 10, 10]
