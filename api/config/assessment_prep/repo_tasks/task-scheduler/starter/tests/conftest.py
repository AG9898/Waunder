import pytest

from scheduler import FakeClock, Scheduler


class Recorder:
    """A handler that records each payload it is called with."""

    def __init__(self, fail_times=0):
        self.calls = []
        self.fail_times = fail_times

    def __call__(self, payload):
        self.calls.append(payload)
        if len(self.calls) <= self.fail_times:
            raise RuntimeError(f"transient failure #{len(self.calls)}")
        return "ok"


@pytest.fixture
def clock():
    return FakeClock()


@pytest.fixture
def scheduler(clock):
    return Scheduler(clock)


@pytest.fixture
def recorder():
    return Recorder


@pytest.fixture
def always_fails():
    return Recorder(fail_times=10**9)
