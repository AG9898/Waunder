from scheduler import PermanentJobError


def test_flaky_job_eventually_succeeds(scheduler, clock, recorder):
    handler = recorder(fail_times=1)
    scheduler.register("work", handler)
    job = scheduler.submit("work", "x")
    scheduler.run_until_idle()
    assert scheduler.status(job)["state"] == "retry_wait"
    assert scheduler.status(job)["next_run_at"] == 1.0
    clock.advance(1)
    scheduler.run_until_idle()
    assert scheduler.status(job)["state"] == "succeeded"
    assert len(handler.calls) == 2


def test_retry_waits_for_backoff(scheduler, clock, recorder):
    handler = recorder(fail_times=2)
    scheduler.register("work", handler)
    scheduler.submit("work")
    scheduler.run_until_idle()
    clock.advance(1)
    scheduler.run_until_idle()
    assert scheduler.next_due_at() == 3.0
    clock.advance(1.5)
    assert scheduler.run_until_idle() == []


def test_permanent_error_dead_letters_immediately(scheduler):
    def handler(payload):
        raise PermanentJobError("bad address")

    scheduler.register("work", handler)
    job = scheduler.submit("work", max_attempts=5)
    scheduler.run_until_idle()
    assert scheduler.status(job)["state"] == "dead"
    assert [d.job_id for d in scheduler.dead_letters] == [job]


def test_job_is_called_at_most_max_attempts_times(scheduler, clock, always_fails):
    scheduler.register("work", always_fails)
    job = scheduler.submit("work", max_attempts=3)
    for _ in range(10):
        scheduler.run_until_idle()
        clock.advance(100)
    assert len(always_fails.calls) == 3
    assert scheduler.status(job)["state"] == "dead"
