import io

from logs import build_report
from logs.ingest import read_entries


def _line(path="/", status=200, latency=10.0, ts="2026-03-01T12:00:00Z"):
    return f'{ts} 10.0.0.1 "GET {path} HTTP/1.1" {status} {latency}ms'


def test_b2_several_malformed_lines_are_each_counted():
    lines = [
        _line("/a"),
        "truncated 10.0.0.1 \"GET /a",
        _line("/b"),
        _line("/c", ts="2026-13-01T00:00:00Z"),
        _line("/d"),
        _line("/e", status=700),
        _line("/f"),
    ]
    result = read_entries("\n".join(lines))
    assert result.skipped == 3
    assert [e.path for e in result.entries] == ["/a", "/b", "/d", "/f"]


def test_b2_malformed_first_line():
    result = read_entries("\n".join(["nonsense", _line("/a"), _line("/b")]))
    assert (result.parsed, result.skipped) == (2, 1)


def test_b2_stream_source():
    text = "\n".join([_line("/a"), "oops", _line("/a"), _line("/a")]) + "\n"
    report = build_report(io.StringIO(text))
    assert (report.parsed, report.skipped) == (3, 1)
    assert report.rows[0].count == 3


def test_b2_report_counts_include_lines_after_a_bad_one():
    lines = [_line("/a", status=500), "bad", _line("/a", status=200), "bad again", _line("/a", status=200),
             _line("/a", status=200)]
    report = build_report("\n".join(lines))
    assert report.skipped == 2
    assert report.rows[0].count == 4
    assert report.rows[0].error_rate == 0.25
