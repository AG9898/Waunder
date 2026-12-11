"""Plain data types shared by the parser, the aggregator and the report layer."""

from __future__ import annotations

from dataclasses import dataclass, field
from datetime import datetime


@dataclass(frozen=True)
class LogEntry:
    """One successfully parsed access-log line."""

    timestamp: datetime
    client_ip: str
    method: str
    path: str
    status: int
    latency_ms: float

    @property
    def is_error(self) -> bool:
        """Server-side failures count as errors; client errors (4xx) do not."""
        return self.status >= 500


@dataclass
class EndpointStats:
    """Running totals for one endpoint while entries are being aggregated."""

    endpoint: str
    count: int = 0
    errors: int = 0
    latencies: list[float] = field(default_factory=list)

    def add(self, entry: LogEntry) -> None:
        self.count += 1
        if entry.is_error:
            self.errors += 1
        self.latencies.append(entry.latency_ms)


@dataclass(frozen=True)
class ReportRow:
    """One row of the endpoint report."""

    endpoint: str
    count: int
    error_rate: float
    p95_ms: float


@dataclass(frozen=True)
class ReportPage:
    """A single page of report rows plus the totals a client needs to page through."""

    rows: list[ReportRow]
    page: int
    page_size: int
    total_rows: int
    total_pages: int
    parsed: int
    skipped: int
