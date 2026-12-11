"""Grouping parsed entries by endpoint and turning the groups into report rows."""

from __future__ import annotations

from collections.abc import Iterable

from logs.models import EndpointStats, LogEntry, ReportRow
from logs.normalize import normalize_path
from logs.stats import error_rate, percentile

P95 = 95


def aggregate(entries: Iterable[LogEntry]) -> dict[str, EndpointStats]:
    """Group entries by normalized endpoint, keeping entries in log order."""
    groups: dict[str, EndpointStats] = {}
    for entry in entries:
        endpoint = normalize_path(entry.path)
        stats = groups.get(endpoint)
        if stats is None:
            stats = groups[endpoint] = EndpointStats(endpoint)
        stats.add(entry)
    return groups


def to_rows(groups: dict[str, EndpointStats]) -> list[ReportRow]:
    """One unsorted report row per endpoint."""
    rows = []
    for stats in groups.values():
        rows.append(
            ReportRow(
                endpoint=stats.endpoint,
                count=stats.count,
                error_rate=error_rate(stats.errors, stats.count),
                p95_ms=percentile(sorted(stats.latencies), P95),
            )
        )
    return rows
