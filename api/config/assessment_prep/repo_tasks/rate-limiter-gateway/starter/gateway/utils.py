"""Small helpers shared by the gateway modules."""
from __future__ import annotations

import math
from collections.abc import Mapping

CLIENT_ID_HEADER = "X-Client-Id"


def normalize_client_id(raw: str) -> str:
    """Canonical form of a client id: surrounding whitespace removed, lower-cased."""
    return raw.strip().lower()


def get_header(headers: Mapping[str, str], name: str) -> str | None:
    """Case-insensitive header lookup (HTTP header names are case-insensitive)."""
    wanted = name.lower()
    for key, value in headers.items():
        if key.lower() == wanted:
            return value
    return None


def client_id_from(headers: Mapping[str, str]) -> str | None:
    """Extract and normalise the calling client's id, or ``None`` when absent/blank."""
    raw = get_header(headers, CLIENT_ID_HEADER)
    if raw is None or not raw.strip():
        return None
    return normalize_client_id(raw)


def format_retry_after(seconds: float) -> str:
    """Render a ``Retry-After`` header value.

    RFC 9110 requires a non-negative integer number of seconds. We round *up* so a client
    that honours the header never retries too early, and never send ``0`` for a rejected
    request (a zero would invite an immediate retry storm).
    """
    return str(max(1, math.ceil(seconds)))
