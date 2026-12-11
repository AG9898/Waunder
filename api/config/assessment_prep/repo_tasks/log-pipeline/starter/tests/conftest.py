import pytest


def _line(path="/", status=200, latency=10.0, ts="2026-03-01T12:00:00Z", method="GET"):
    return f'{ts} 10.0.0.1 "{method} {path} HTTP/1.1" {status} {latency}ms'


@pytest.fixture
def make_line():
    """Build one well-formed access-log line."""
    return _line
