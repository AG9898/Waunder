"""Parsing of single access-log lines.

Line format (one request per line, fields separated by single spaces)::

    <timestamp> <client-ip> "<METHOD> <path> HTTP/<version>" <status> <latency>ms

for example::

    2026-03-01T12:00:05Z 10.0.0.7 "GET /api/users/42?verbose=1 HTTP/1.1" 200 12.5ms
"""

from __future__ import annotations

import re

from logs.models import LogEntry
from logs.timeutil import parse_timestamp

_LINE = re.compile(
    r'^(?P<ts>\S+) (?P<ip>\S+) "(?P<method>[A-Z]+) (?P<path>/\S*) HTTP/\d\.\d" '
    r"(?P<status>\d{3}) (?P<latency>\d+(?:\.\d+)?)ms$"
)


class MalformedLineError(ValueError):
    """Raised when a line does not match the documented access-log format."""

    def __init__(self, line: str, reason: str) -> None:
        super().__init__(f"{reason}: {line!r}")
        self.line = line
        self.reason = reason


def parse_line(line: str) -> LogEntry:
    """Parse one log line. Raises :class:`MalformedLineError` if it is not valid."""
    match = _LINE.match(line)
    if match is None:
        raise MalformedLineError(line, "line does not match the log format")

    try:
        timestamp = parse_timestamp(match["ts"])
    except ValueError as exc:
        raise MalformedLineError(line, f"bad timestamp ({exc})") from exc

    status = int(match["status"])
    if not 100 <= status <= 599:
        raise MalformedLineError(line, f"status {status} out of range")

    return LogEntry(
        timestamp=timestamp,
        client_ip=match["ip"],
        method=match["method"],
        path=match["path"],
        status=status,
        latency_ms=float(match["latency"]),
    )
