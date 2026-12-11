"""Access-log analytics: parse request logs and report per-endpoint traffic.

The public entry point is :func:`logs.report.build_report`; the command-line wrapper
lives in :mod:`logs.cli`.
"""

from logs.report import build_report

__all__ = ["build_report"]
