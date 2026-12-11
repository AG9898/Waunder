"""Plain data types passed between the gateway layers."""
from __future__ import annotations

from dataclasses import dataclass, field
from typing import Any


@dataclass
class Request:
    """An inbound HTTP request as seen by the middleware chain."""

    method: str
    path: str
    headers: dict[str, str] = field(default_factory=dict)
    body: Any = None


@dataclass
class Response:
    """An outbound HTTP response."""

    status: int
    body: Any = None
    headers: dict[str, str] = field(default_factory=dict)


@dataclass(frozen=True)
class Decision:
    """The limiter's verdict for one request.

    ``remaining`` is how many more requests the client may make in the current window after
    this one. ``retry_after`` is the number of **seconds** (may be fractional) until the
    client's next request would be allowed; it is ``0.0`` whenever ``allowed`` is true.
    """

    allowed: bool
    remaining: int
    retry_after: float = 0.0
