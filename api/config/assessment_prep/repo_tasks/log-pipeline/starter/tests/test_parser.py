from datetime import datetime, timezone

import pytest

from logs.ingest import read_entries
from logs.parser import MalformedLineError, parse_line


def test_parses_a_documented_line():
    entry = parse_line('2026-03-01T12:00:05Z 10.0.0.7 "GET /api/users/42?verbose=1 HTTP/1.1" 200 12.5ms')
    assert entry.timestamp == datetime(2026, 3, 1, 12, 0, 5, tzinfo=timezone.utc)
    assert entry.client_ip == "10.0.0.7"
    assert entry.method == "GET"
    assert entry.path == "/api/users/42?verbose=1"
    assert entry.status == 200
    assert entry.latency_ms == 12.5


@pytest.mark.parametrize(
    "line",
    [
        '2026-03-01T12:00:05Z 10.0.0.7 "GET /x HTTP/1.1" 200',
        '2026-02-30T12:00:05Z 10.0.0.7 "GET /x HTTP/1.1" 200 5ms',
        '2026-03-01T12:00:05Z 10.0.0.7 "GET /x HTTP/1.1" 999 5ms',
    ],
)
def test_rejects_malformed_lines(line):
    with pytest.raises(MalformedLineError):
        parse_line(line)


def test_blank_and_comment_lines_are_not_counted(make_line):
    text = "\n".join(["# header", "", make_line("/a"), "   ", make_line("/b")])
    result = read_entries(text)
    assert result.parsed == 2
    assert result.skipped == 0


def test_a_malformed_line_is_skipped_and_parsing_continues(make_line):
    text = "\n".join([make_line("/a"), make_line("/b"), "garbage", make_line("/c"), make_line("/d")])
    result = read_entries(text)
    assert result.skipped == 1
    assert [e.path for e in result.entries] == ["/a", "/b", "/c", "/d"]
