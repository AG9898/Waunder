"""Timestamp helpers.

Access logs are written in UTC with a trailing ``Z`` (``2026-03-01T12:00:05Z``). Fractional
seconds and numeric offsets are not part of the documented format and are rejected.
"""

from __future__ import annotations

from datetime import datetime, timezone

_FORMAT = "%Y-%m-%dT%H:%M:%SZ"


def parse_timestamp(text: str) -> datetime:
    """Parse a log timestamp into an aware UTC datetime.

    Raises ``ValueError`` for anything that is not exactly the documented format,
    including impossible dates such as ``2026-02-30``.
    """
    # strptime accepts single-digit fields ("2026-3-1T..."), which the writer never
    # produces; insist on the fixed width so a corrupted line is not silently accepted.
    if len(text) != 20:
        raise ValueError(f"unexpected timestamp length: {text!r}")
    return datetime.strptime(text, _FORMAT).replace(tzinfo=timezone.utc)


def format_timestamp(value: datetime) -> str:
    """Inverse of :func:`parse_timestamp`."""
    return value.astimezone(timezone.utc).strftime(_FORMAT)
