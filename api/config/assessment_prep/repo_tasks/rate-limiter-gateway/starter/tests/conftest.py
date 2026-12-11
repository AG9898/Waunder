import pytest

from gateway import GatewayConfig, ManualClock, Request, build_gateway


@pytest.fixture
def clock():
    return ManualClock()


@pytest.fixture
def config():
    return GatewayConfig(client_plans={"acme": "pro", "initech": "batch"})


@pytest.fixture
def gateway(config, clock):
    return build_gateway(config, clock)


@pytest.fixture
def call(gateway):
    def _call(client_id=None, path="/v1/orders"):
        headers = {} if client_id is None else {"X-Client-Id": client_id}
        return gateway(Request("GET", path, headers))

    return _call
