"""Plan definitions and gateway configuration.

A *plan* says how many requests a client may make inside a rolling window. Clients are mapped
to plans by id; any client without an explicit mapping falls back to ``default_plan``.
"""
from __future__ import annotations

from collections.abc import Collection, Mapping
from dataclasses import dataclass, field

from gateway.utils import normalize_client_id


@dataclass(frozen=True)
class Plan:
    """A request quota: at most ``limit`` requests in any ``window_seconds``-long window."""

    name: str
    limit: int
    window_seconds: int

    def __post_init__(self) -> None:
        if self.limit < 1:
            raise ValueError(f"plan {self.name!r}: limit must be at least 1")
        if self.window_seconds < 1:
            raise ValueError(f"plan {self.name!r}: window_seconds must be at least 1")


PLANS: dict[str, Plan] = {
    "free": Plan("free", limit=5, window_seconds=60),
    "pro": Plan("pro", limit=100, window_seconds=60),
    "enterprise": Plan("enterprise", limit=1000, window_seconds=60),
    # Batch exporters run hourly and are allowed a larger, slower budget.
    "batch": Plan("batch", limit=20, window_seconds=3600),
}


@dataclass(frozen=True)
class GatewayConfig:
    """Static configuration for one gateway instance.

    ``client_plans`` maps client ids to plan names. Ids are matched after normalisation
    (see :func:`gateway.utils.normalize_client_id`), so ``"Acme"`` and ``" acme "`` are the
    same client.

    ``exempt_clients`` lists client ids (matched the same way) that bypass rate limiting
    entirely: they are never throttled, consume no quota and get no rate-limit headers.
    """

    plans: Mapping[str, Plan] = field(default_factory=lambda: dict(PLANS))
    client_plans: Mapping[str, str] = field(default_factory=dict)
    default_plan: str = "free"
    exempt_clients: Collection[str] = frozenset()

    def __post_init__(self) -> None:
        if self.default_plan not in self.plans:
            raise ValueError(f"unknown default plan {self.default_plan!r}")
        for client, plan_name in self.client_plans.items():
            if plan_name not in self.plans:
                raise ValueError(f"client {client!r} mapped to unknown plan {plan_name!r}")

    def known_clients(self) -> list[str]:
        """Normalised ids of every client that has an explicit plan mapping."""
        return [normalize_client_id(c) for c in self.client_plans]

    def is_exempt(self, client_id: str) -> bool:
        """Whether ``client_id`` is on the rate-limit allowlist."""
        wanted = normalize_client_id(client_id)
        return any(normalize_client_id(c) == wanted for c in self.exempt_clients)

    def plan_for(self, client_id: str) -> Plan:
        """Return the plan for ``client_id`` (already normalised or not)."""
        wanted = normalize_client_id(client_id)
        for client, plan_name in self.client_plans.items():
            if normalize_client_id(client) == wanted:
                return self.plans[plan_name]
        return self.plans[self.default_plan]
