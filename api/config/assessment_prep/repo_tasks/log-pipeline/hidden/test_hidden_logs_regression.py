from logs import build_report
from logs.ingest import read_entries
from logs.normalize import normalize_path
from logs.stats import percentile


def _line(path="/", status=200, latency=10.0, ts="2026-03-01T12:00:00Z"):
    return f'{ts} 10.0.0.1 "GET {path} HTTP/1.1" {status} {latency}ms'


def test_regression_blank_and_comment_lines_not_skipped():
    result = read_entries("\n\n# comment\n" + _line("/a") + "\n   \n")
    assert (result.parsed, result.skipped) == (1, 0)


def test_regression_client_errors_are_not_errors():
    text = "\n".join([_line("/a", status=404), _line("/a", status=400), _line("/a", status=502), _line("/a")])
    assert build_report(text).rows[0].error_rate == 0.25


def test_regression_mixed_segments_are_kept():
    assert normalize_path("/v2/orders") == "/v2/orders"
    assert normalize_path("/users/abc123/profile") == "/users/abc123/profile"
    assert normalize_path("/users/me") == "/users/me"


def test_regression_root_and_query_normalization():
    assert normalize_path("/") == "/"
    assert normalize_path("/?q=1") == "/"
    assert normalize_path("/search/?q=1#top") == "/search"


def test_regression_pages_partition_the_sorted_rows():
    text = "\n".join(_line(f"/e{i:02d}") for i in range(11))
    full = build_report(text, sort_by="endpoint", descending=False, page_size=100).rows
    paged = []
    for page in range(1, 5):
        report = build_report(text, sort_by="endpoint", descending=False, page=page, page_size=3)
        assert report.total_pages == 4
        paged += report.rows
    assert paged == full
    assert build_report(text, page=9, page_size=3).rows == []


def test_regression_ties_break_by_endpoint_ascending():
    text = "\n".join([_line("/c"), _line("/a"), _line("/b"), _line("/b")])
    report = build_report(text, sort_by="count", descending=True)
    assert [r.endpoint for r in report.rows] == ["/b", "/a", "/c"]


def test_regression_percentile_helper_on_sorted_input():
    assert percentile([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20], 95) == 19
    assert percentile([42.0], 95) == 42.0


def test_regression_empty_log_has_one_empty_page():
    report = build_report("")
    assert (report.rows, report.total_rows, report.total_pages, report.skipped) == ([], 0, 1, 0)
