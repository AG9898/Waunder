"""The rate-limiting middleware that wraps every downstream handler."""
from __future__ import annotations

from collections.abc import Callable

from gateway.config import GatewayConfig, Plan
from gateway.limiter import SlidingWindowLimiter
from gateway.models import Decision, Request, Response
from gateway.utils import client_id_from, format_retry_after

Handler = Callable[[Request], Response]

# Infrastructure probes must never be throttled or require a client id.
UNMETERED_PATHS = frozenset({"/health", "/ready"})


def rate_limit_headers(plan: Plan, decision: Decision) -> dict[str, str]:
    """The informational headers attached to every metered response."""
    return {
        "X-RateLimit-Limit": str(plan.limit),
        "X-RateLimit-Remaining": str(decision.remaining),
    }


class RateLimitMiddleware:
    """Enforces per-client quotas in front of ``app``.

    * Requests to :data:`UNMETERED_PATHS` go straight through.
    * Requests without a client id are rejected with 401.
    * Over-quota requests get 429 with ``Retry-After`` and never reach ``app``.
    """

    def __init__(self, app: Handler, limiter: SlidingWindowLimiter, config: GatewayConfig) -> None:
        self.app = app
        self.limiter = limiter
        self.config = config

    def __call__(self, request: Request) -> Response:
        if request.path in UNMETERED_PATHS:
            return self.app(request)

        client_id = client_id_from(request.headers)
        if client_id is None:
            return Response(401, {"error": "missing_client_id"})

        if self.config.is_exempt(client_id):
            return self.app(request)

        plan = self.config.plan_for(client_id)
        decision = self.limiter.check(client_id, plan)
        headers = rate_limit_headers(plan, decision)

        if not decision.allowed:
            headers["Retry-After"] = format_retry_after(decision.retry_after)
            return Response(429, {"error": "rate_limited", "plan": plan.name}, headers)

        response = self.app(request)
        response.headers.update(headers)
        return response
