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


def test_b1_large_batch_runs_in_submission_order():
    _, s = make()
    h = Recorder()
    s.register("work", h)
    for i in range(1, 26):
        s.submit("work", i)
    s.run_until_idle()
    assert h.calls == list(range(1, 26))


def test_b1_caller_supplied_ids_do_not_reorder():
    _, s = make()
    h = Recorder()
    s.register("work", h)
    for job_id in ["zeta", "alpha", "mike", "bravo"]:
        s.submit("work", job_id, job_id=job_id)
    assert s.run_until_idle() == ["zeta", "alpha", "mike", "bravo"]


def test_b1_fifo_within_each_priority_band():
    _, s = make()
    h = Recorder()
    s.register("work", h)
    plan = [(1, "a")] + [(5, f"h{i}") for i in range(1, 12)] + [(1, "b"), (1, "c")]
    for priority, label in plan:
        s.submit("work", label, priority=priority)
    s.run_until_idle()
    assert h.calls == [f"h{i}" for i in range(1, 12)] + ["a", "b", "c"]


def test_b1_simulator_order():
    from scheduler.cli import simulate

    script = "\n".join(["submit work id=report-b", "submit work id=report-a", "submit work id=report-c", "run"])
    assert simulate(script, {"work": Recorder()})[-1] == "ran report-b report-a report-c"
