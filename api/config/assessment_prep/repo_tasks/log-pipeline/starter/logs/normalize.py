"""Turning a raw request path into the endpoint name used for grouping."""

from __future__ import annotations


def normalize_path(path: str) -> str:
    """Return the endpoint key for a request path.

    * the query string and fragment are dropped (``/search?q=x`` -> ``/search``);
    * a trailing slash is dropped, except for the root (``/users/`` -> ``/users``);
    * case is preserved, since the upstream router is case-sensitive.
    """
    path = path.split("?", 1)[0].split("#", 1)[0]
    if len(path) > 1:
        path = path.rstrip("/")
    return path or "/"
