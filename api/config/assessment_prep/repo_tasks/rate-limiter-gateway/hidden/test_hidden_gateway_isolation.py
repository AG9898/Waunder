from gateway import GatewayConfig, ManualClock, Request, build_gateway
from gateway.store import InMemoryStore


def _gw(**config):
    clock = ManualClock()
    return build_gateway(GatewayConfig(**config), clock), clock


def _get(gw, client):
    return gw(Request("GET", "/v1/items", {"X-Client-Id": client}))


def test_b1_configured_clients_have_independent_quotas():
    gw, _ = _gw(client_plans={"acme": "free", "globex": "free"})
    for _ in range(5):
        assert _get(gw, "acme").status == 200
    assert _get(gw, "acme").status == 429
    assert _get(gw, "globex").status == 200


def test_b1_remaining_header_not_affected_by_other_configured_client():
    gw, _ = _gw(client_plans={"acme": "pro", "globex": "pro", "hooli": "pro"})
    for _ in range(7):
        _get(gw, "acme")
    response = _get(gw, "hooli")
    assert response.headers["X-RateLimit-Remaining"] == "99"


def test_b1_store_preloaded_logs_are_separate():
    store = InMemoryStore(preload=["a", "b"])
    store.record("a", 10)
    store.record("a", 20)
    assert store.timestamps("b") == []
    assert store.timestamps("a") == [10, 20]


def test_b1_configured_and_differently_cased_client_still_isolated():
    gw, _ = _gw(client_plans={"Acme": "free", "Globex": "free"})
    for _ in range(5):
        _get(gw, " GLOBEX ")
    assert _get(gw, "acme").status == 200
    assert _get(gw, "globex").status == 429


def test_regression_unconfigured_clients_are_independent():
    gw, _ = _gw()
    for _ in range(5):
        _get(gw, "walk-in-1")
    assert _get(gw, "walk-in-1").status == 429
    assert _get(gw, "walk-in-2").status == 200


def test_regression_plan_lookup_is_case_insensitive():
    gw, _ = _gw(client_plans={"Acme": "pro"})
    response = _get(gw, "  ACME ")
    assert response.headers["X-RateLimit-Limit"] == "100"
