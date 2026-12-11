import io

from logs import build_report
from logs.cli import render


def _line(path="/", status=200, latency=10.0, ts="2026-03-01T12:00:00Z"):
    return f'{ts} 10.0.0.1 "GET {path} HTTP/1.1" {status} {latency}ms'


def _report(latencies, path="/a", **kw):
    return build_report("\n".join(_line(path, latency=v) for v in latencies), **kw)


def test_b1_reported_example():
    report = _report([950, 900] + list(range(10, 28)), path="/api/search")
    assert report.rows[0].p95_ms == 900


def test_b1_descending_log_order():
    report = _report(list(range(100, 0, -1)))
    assert report.rows[0].p95_ms == 95


def test_b1_small_endpoint_with_slow_first_request():
    report = _report([300, 5, 6])
    assert report.rows[0].p95_ms == 300


def test_b1_sorting_by_p95_uses_true_percentile():
    lines = [_line("/slow", latency=v) for v in [800, 1, 2, 3]]
    lines += [_line("/steady", latency=v) for v in [50, 50, 50, 50]]
    report = build_report("\n".join(lines), sort_by="p95")
    assert [(r.endpoint, r.p95_ms) for r in report.rows] == [("/slow", 800), ("/steady", 50)]


def test_b1_cli_shows_true_percentile():
    text = "\n".join(_line("/x", latency=v) for v in [70.5, 2, 3, 4, 5]) + "\n"
    out = render([], io.StringIO(text))
    assert "70.5" in out.splitlines()[1]
