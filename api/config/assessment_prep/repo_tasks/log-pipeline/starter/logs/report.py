"""The report service: log text in, one sorted page of endpoint rows out."""

from __future__ import annotations

from collections.abc import Callable, Iterable

from logs.aggregate import aggregate, to_rows
from logs.ingest import read_entries
from logs.models import ReportPage, ReportRow
from logs.pagination import paginate, total_pages

SORT_KEYS: dict[str, Callable[[ReportRow], object]] = {
    "count": lambda row: row.count,
    "error_rate": lambda row: row.error_rate,
    "p95": lambda row: row.p95_ms,
    "endpoint": lambda row: row.endpoint,
}

DEFAULT_PAGE_SIZE = 20


def sort_rows(rows: list[ReportRow], sort_by: str, descending: bool) -> list[ReportRow]:
    """Sort by *sort_by*; ties are always broken by endpoint name, ascending."""
    if sort_by not in SORT_KEYS:
        raise ValueError(f"unknown sort key {sort_by!r}; expected one of {sorted(SORT_KEYS)}")
    ordered = sorted(rows, key=lambda row: row.endpoint)
    # sorted() is stable, so the endpoint order survives among equal keys.
    return sorted(ordered, key=SORT_KEYS[sort_by], reverse=descending)


def build_report(
    source: str | Iterable[str],
    *,
    sort_by: str = "count",
    descending: bool = True,
    page: int = 1,
    page_size: int = DEFAULT_PAGE_SIZE,
) -> ReportPage:
    """Parse *source*, aggregate per endpoint, and return one page of sorted rows."""
    parsed = read_entries(source)
    rows = sort_rows(to_rows(aggregate(parsed.entries)), sort_by, descending)
    return ReportPage(
        rows=paginate(rows, page, page_size),
        page=page,
        page_size=page_size,
        total_rows=len(rows),
        total_pages=total_pages(len(rows), page_size),
        parsed=parsed.parsed,
        skipped=parsed.skipped,
    )
