from gateway import GatewayConfig, ManualClock, Request, build_gateway


def test_missing_client_id_is_rejected(call):
    assert call(None).status == 401


def test_health_is_never_limited(call):
    for _ in range(50):
        assert call(None, path="/health").status == 200


def test_allowed_response_carries_rate_limit_headers(call):
    response = call("acme")
    assert response.status == 200
    assert response.headers["X-RateLimit-Limit"] == "100"
    assert response.headers["X-RateLimit-Remaining"] == "99"


def test_over_quota_gets_429_with_retry_after_in_seconds(call):
    for _ in range(5):
        assert call("walk-in").status == 200
    response = call("walk-in")
    assert response.status == 429
    assert response.headers["Retry-After"] == "60"


def test_exempt_clients_bypass_the_limit():
    clock = ManualClock()
    gateway = build_gateway(GatewayConfig(exempt_clients={"svc-monitor"}), clock)
    for _ in range(20):
        response = gateway(Request("GET", "/v1/orders", {"X-Client-Id": "svc-monitor"}))
        assert response.status == 200
