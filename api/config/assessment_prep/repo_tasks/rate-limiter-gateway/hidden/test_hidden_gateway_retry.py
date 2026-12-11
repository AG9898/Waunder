from gateway import PLANS, GatewayConfig, ManualClock, Request, build_gateway
from gateway.limiter import SlidingWindowLimiter
from gateway.store import InMemoryStore

FREE = PLANS["free"]


def _get(gw, client="walk-in"):
    return gw(Request("GET", "/v1/items", {"X-Client-Id": client}))


def test_b2_decision_retry_after_is_in_seconds():
    clock = ManualClock()
    limiter = SlidingWindowLimiter(InMemoryStore(), clock)
    for _ in range(FREE.limit):
        limiter.check("c", FREE)
    clock.advance(ms=250)
    decision = limiter.check("c", FREE)
    assert not decision.allowed
    assert abs(decision.retry_after - 59.75) < 1e-9


def test_b2_header_rounds_up_partial_seconds():
    clock = ManualClock()
    gw = build_gateway(GatewayConfig(), clock)
    for _ in range(5):
        _get(gw)
    clock.advance(seconds=20.5)
    assert _get(gw).headers["Retry-After"] == "40"


def test_b2_header_never_zero_near_window_end():
    clock = ManualClock()
    gw = build_gateway(GatewayConfig(), clock)
    for _ in range(5):
        _get(gw)
    clock.advance(ms=59_600)
    assert _get(gw).headers["Retry-After"] == "1"


def test_b2_retry_after_uses_hourly_plan_window():
    clock = ManualClock()
    gw = build_gateway(GatewayConfig(client_plans={"initech": "batch"}), clock)
    for _ in range(20):
        assert _get(gw, "initech").status == 200
        clock.advance(seconds=60)
    # oldest request was 20 minutes ago; it expires 40 minutes from now
    assert _get(gw, "initech").headers["Retry-After"] == "2400"


def test_regression_request_exactly_one_window_later_is_allowed():
    clock = ManualClock()
    gw = build_gateway(GatewayConfig(), clock)
    for _ in range(5):
        _get(gw)
    clock.advance(seconds=60)
    assert _get(gw).status == 200


def test_regression_one_ms_before_window_end_still_limited():
    clock = ManualClock()
    gw = build_gateway(GatewayConfig(), clock)
    for _ in range(5):
        _get(gw)
    clock.advance(ms=59_999)
    response = _get(gw)
    assert response.status == 429
    assert response.headers["X-RateLimit-Remaining"] == "0"


def test_regression_blocked_request_never_reaches_handler():
    calls = []

    def app(request):
        calls.append(request.path)
        from gateway import Response

        return Response(200, {})

    gw = build_gateway(GatewayConfig(), ManualClock(), app)
    for _ in range(8):
        _get(gw)
    assert len(calls) == 5
