"""Wiring: builds a ready-to-use gateway around a downstream handler."""
from __future__ import annotations

from gateway.clock import Clock, SystemClock
from gateway.config import GatewayConfig
from gateway.limiter import SlidingWindowLimiter
from gateway.middleware import Handler, RateLimitMiddleware
from gateway.models import Request, Response
from gateway.store import InMemoryStore


def echo_handler(request: Request) -> Response:
    """Default downstream handler: echoes the method and path. Handy for smoke tests."""
    return Response(200, {"method": request.method, "path": request.path})


def build_gateway(
    config: GatewayConfig | None = None,
    clock: Clock | None = None,
    app: Handler | None = None,
) -> RateLimitMiddleware:
    """Assemble store, limiter and middleware.

    The returned middleware exposes ``.limiter`` (and ``.limiter.store``) for inspection.
    """
    config = config or GatewayConfig()
    store = InMemoryStore(preload=config.known_clients())
    limiter = SlidingWindowLimiter(store, clock or SystemClock())
    return RateLimitMiddleware(app or echo_handler, limiter, config)
