# logreport

A small analytics pipeline for web access logs. It parses raw log text, groups requests by
endpoint, and returns a sorted, paginated report with request count, error rate and p95
latency per endpoint.

## Log format

One request per line:

```
<timestamp> <client-ip> "<METHOD> <path> HTTP/<version>" <status> <latency>ms
2026-03-01T12:00:05Z 10.0.0.7 "GET /api/users/42?verbose=1 HTTP/1.1" 200 12.5ms
```

* Timestamps are UTC, second precision, with a trailing `Z`.
* Blank lines and lines starting with `#` are ignored and not counted.
* Any other line that does not match the format (bad timestamp, status outside 100-599,
  truncated line, ...) is **skipped and counted** in `skipped`; parsing continues.

## Report

`logs.build_report(source, *, sort_by="count", descending=True, page=1, page_size=20)`

* `source` is a string or any iterable of lines (e.g. `io.StringIO`).
* Endpoints are the request path with the query string, fragment and trailing slash removed.
* `error_rate` is the fraction of requests with a 5xx status, rounded to 4 decimals.
  4xx responses are client errors and do not count.
* `p95_ms` is the nearest-rank 95th percentile of the endpoint's latencies: the value at
  rank `ceil(0.95 * n)` of the latencies sorted ascending (so always an observed value).
* `sort_by` is one of `count`, `error_rate`, `p95`, `endpoint`. Ties are broken by endpoint
  name, ascending, regardless of direction.
* `page` is 1-based. `total_pages` is at least 1; a page past the end has no rows.

The returned `ReportPage` also carries `total_rows`, `parsed` and `skipped`.

## Layout

| Module | Purpose |
|---|---|
| `logs/parser.py` | one line -> `LogEntry` |
| `logs/ingest.py` | whole log -> entries + skipped count |
| `logs/normalize.py` | request path -> endpoint key |
| `logs/aggregate.py` | entries -> per-endpoint stats -> rows |
| `logs/stats.py` | percentile / error-rate helpers |
| `logs/pagination.py` | page slicing |
| `logs/report.py` | the public `build_report` service |
| `logs/cli.py` | text rendering for the command line |

## Tests

```
pytest tests
```
