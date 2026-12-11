from gateway import PLANS
from gateway.limiter import SlidingWindowLimiter
from gateway.store import InMemoryStore

FREE = PLANS["free"]


def make(clock):
    return SlidingWindowLimiter(InMemoryStore(), clock)


def test_allows_up_to_the_limit_then_rejects(clock):
    limiter = make(clock)
    results = [limiter.check("c1", FREE).allowed for _ in range(FREE.limit + 1)]
    assert results == [True] * FREE.limit + [False]


def test_remaining_counts_down(clock):
    limiter = make(clock)
    remaining = [limiter.check("c1", FREE).remaining for _ in range(FREE.limit)]
    assert remaining == [4, 3, 2, 1, 0]


def test_old_requests_expire_after_the_window(clock):
    limiter = make(clock)
    for _ in range(FREE.limit):
        limiter.check("c1", FREE)
    clock.advance(seconds=61)
    assert limiter.check("c1", FREE).allowed


def test_rejected_requests_are_not_recorded(clock):
    limiter = make(clock)
    for _ in range(FREE.limit + 3):
        limiter.check("c1", FREE)
    assert len(limiter.store.timestamps("c1")) == FREE.limit
