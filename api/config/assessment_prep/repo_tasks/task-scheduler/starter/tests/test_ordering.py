def test_higher_priority_runs_first(scheduler, recorder):
    handler = recorder()
    scheduler.register("work", handler)
    scheduler.submit("work", "low", priority=1)
    scheduler.submit("work", "high", priority=9)
    scheduler.submit("work", "mid", priority=5)
    scheduler.run_until_idle()
    assert handler.calls == ["high", "mid", "low"]


def test_equal_priority_is_fifo(scheduler, recorder):
    handler = recorder()
    scheduler.register("work", handler)
    for i in range(1, 13):
        scheduler.submit("work", i)
    scheduler.run_until_idle()
    assert handler.calls == list(range(1, 13))


def test_ids_are_sequential(scheduler, recorder):
    scheduler.register("work", recorder())
    assert [scheduler.submit("work") for _ in range(3)] == ["job-1", "job-2", "job-3"]
