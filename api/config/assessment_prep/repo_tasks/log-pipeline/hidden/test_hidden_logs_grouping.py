from logs import build_report
from logs.normalize import normalize_path


def _line(path="/", status=200, latency=10.0, ts="2026-03-01T12:00:00Z"):
    return f'{ts} 10.0.0.1 "GET {path} HTTP/1.1" {status} {latency}ms'


def test_b3_numeric_ids_group_together():
    text = "\n".join([_line("/users/123"), _line("/users/456"), _line("/users/7", status=503)])
    report = build_report(text)
    assert [(r.endpoint, r.count, r.error_rate) for r in report.rows] == [("/users/{id}", 3, 0.3333)]


def test_b3_every_numeric_segment_is_replaced():
    assert normalize_path("/orders/123/items/456") == "/orders/{id}/items/{id}"


def test_b3_combines_with_query_and_trailing_slash():
    assert normalize_path("/users/0042/?expand=1") == "/users/{id}"
    assert normalize_path("/123") == "/{id}"


def test_b3_grouping_affects_percentile_and_count():
    text = "\n".join([_line("/files/1", latency=5), _line("/files/2", latency=500), _line("/files/latest", latency=1)])
    rows = {r.endpoint: r for r in build_report(text).rows}
    assert set(rows) == {"/files/{id}", "/files/latest"}
    assert rows["/files/{id}"].count == 2
    assert rows["/files/{id}"].p95_ms == 500
