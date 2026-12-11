from gateway import GatewayConfig, ManualClock, Request, build_gateway


def _get(gw, client, path="/v1/items"):
    return gw(Request("GET", path, {"X-Client-Id": client}))


def test_b3_exempt_client_never_throttled():
    gw = build_gateway(GatewayConfig(exempt_clients={"svc-billing"}), ManualClock())
    assert all(_get(gw, "svc-billing").status == 200 for _ in range(50))


def test_b3_exempt_ids_matched_like_plan_ids():
    gw = build_gateway(GatewayConfig(exempt_clients=["Svc-Billing"]), ManualClock())
    assert all(_get(gw, "  svc-BILLING ").status == 200 for _ in range(10))


def test_b3_exempt_responses_have_no_rate_limit_headers():
    gw = build_gateway(GatewayConfig(exempt_clients={"svc-billing"}), ManualClock())
    response = _get(gw, "svc-billing")
    assert response.status == 200
    assert not [h for h in response.headers if h.lower().startswith("x-ratelimit")]


def test_b3_exempt_requests_consume_no_quota():
    config = GatewayConfig(client_plans={"svc-billing": "free"}, exempt_clients={"svc-billing"})
    gw = build_gateway(config, ManualClock())
    for _ in range(10):
        _get(gw, "svc-billing")
    assert gw.limiter.remaining("svc-billing", config.plan_for("svc-billing")) == 5


def test_b3_other_clients_still_limited_with_allowlist():
    gw = build_gateway(GatewayConfig(exempt_clients={"svc-billing"}), ManualClock())
    for _ in range(5):
        _get(gw, "walk-in")
    assert _get(gw, "walk-in").status == 429
    assert _get(gw, "svc-billing").status == 200


def test_regression_missing_client_id_still_401():
    gw = build_gateway(GatewayConfig(), ManualClock())
    assert gw(Request("GET", "/v1/items", {})).status == 401
    assert gw(Request("GET", "/v1/items", {"X-Client-Id": "   "})).status == 401
