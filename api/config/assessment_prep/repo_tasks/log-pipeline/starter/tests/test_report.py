import io

from logs import build_report
from logs.cli import render


def test_counts_and_error_rate(make_line):
    text = "\n".join(
        [make_line("/a", 200), make_line("/a", 503), make_line("/a", 404), make_line("/a", 200), make_line("/b")]
    )
    report = build_report(text)
    rows = {row.endpoint: row for row in report.rows}
    assert rows["/a"].count == 4
    assert rows["/a"].error_rate == 0.25
    assert rows["/b"].count == 1


def test_query_string_and_trailing_slash_group_together(make_line):
    text = "\n".join([make_line("/search?q=1"), make_line("/search/"), make_line("/search")])
    report = build_report(text)
    assert [(r.endpoint, r.count) for r in report.rows] == [("/search", 3)]


def test_p95_of_a_small_endpoint(make_line):
    latencies = [10, 20, 30, 40, 50, 60, 70, 80, 90, 100]
    report = build_report("\n".join(make_line("/a", latency=v) for v in latencies))
    assert report.rows[0].p95_ms == 100


def test_p95_does_not_depend_on_log_order(make_line):
    latencies = [950, 900] + list(range(10, 28))
    report = build_report("\n".join(make_line("/api/search", latency=v) for v in latencies))
    assert report.rows[0].p95_ms == 900


def test_pages_cover_every_row_once(make_line):
    text = "\n".join(make_line(f"/e{i}") for i in range(7))
    pages = [build_report(text, sort_by="endpoint", descending=False, page=p, page_size=3) for p in (1, 2, 3)]
    assert [len(p.rows) for p in pages] == [3, 3, 1]
    assert pages[0].total_pages == 3


def test_cli_renders_a_footer(make_line):
    out = render(["--page-size", "5"], io.StringIO(make_line("/a") + "\n" + make_line("/b") + "\n"))
    assert out.splitlines()[-1] == "page 1/1 - 2 endpoints, 2 requests, 0 skipped"
