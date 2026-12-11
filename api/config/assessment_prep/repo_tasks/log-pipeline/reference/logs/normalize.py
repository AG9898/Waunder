"""Turning a raw request path into the endpoint name used for grouping."""

from __future__ import annotations

import re

ID_PLACEHOLDER = "{id}"
_NUMERIC_SEGMENT = re.compile(r"[0-9]+")


def normalize_path(path: str) -> str:
    """Return the endpoint key for a request path.

    * the query string and fragment are dropped (``/search?q=x`` -> ``/search``);
    * a trailing slash is dropped, except for the root (``/users/`` -> ``/users``);
    * case is preserved, since the upstream router is case-sensitive;
    * a segment made only of the digits 0-9 becomes ``{id}`` (``/users/42`` -> ``/users/{id}``);
      segments that mix letters and digits (``v2``, ``abc123``) are kept.
    """
    path = path.split("?", 1)[0].split("#", 1)[0]
    if len(path) > 1:
        path = path.rstrip("/")
    segments = [ID_PLACEHOLDER if _NUMERIC_SEGMENT.fullmatch(seg) else seg for seg in path.split("/")]
    return "/".join(segments) or "/"
