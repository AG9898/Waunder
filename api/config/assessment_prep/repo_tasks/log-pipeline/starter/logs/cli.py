"""Command-line style entry point: ``python -m logs.cli [options] < access.log``."""

from __future__ import annotations

import argparse
import sys
from typing import TextIO

from logs.report import DEFAULT_PAGE_SIZE, SORT_KEYS, build_report


def _parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(prog="logreport", description="Per-endpoint access-log report")
    parser.add_argument("--sort", choices=sorted(SORT_KEYS), default="count")
    parser.add_argument("--asc", action="store_true", help="sort ascending (default: descending)")
    parser.add_argument("--page", type=int, default=1)
    parser.add_argument("--page-size", type=int, default=DEFAULT_PAGE_SIZE)
    return parser


def render(argv: list[str], stdin: TextIO) -> str:
    """Run the report over *stdin* and return the text the CLI would print."""
    args = _parser().parse_args(argv)
    report = build_report(
        stdin, sort_by=args.sort, descending=not args.asc, page=args.page, page_size=args.page_size
    )
    lines = [f"{'endpoint':<32} {'count':>7} {'errors':>8} {'p95 ms':>9}"]
    for row in report.rows:
        lines.append(f"{row.endpoint:<32} {row.count:>7} {row.error_rate:>8.2%} {row.p95_ms:>9.1f}")
    lines.append(
        f"page {report.page}/{report.total_pages} - {report.total_rows} endpoints, "
        f"{report.parsed} requests, {report.skipped} skipped"
    )
    return "\n".join(lines)


def main() -> None:  # pragma: no cover - thin wrapper
    print(render(sys.argv[1:], sys.stdin))


if __name__ == "__main__":  # pragma: no cover
    main()
