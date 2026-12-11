# gateway — per-client rate limiting

Middleware for the internal API gateway. Every request carries an `X-Client-Id` header; the
middleware looks up the client's plan, decides whether the request fits in the plan's quota,
and either forwards it to the downstream handler or answers `429 Too Many Requests`.

## Algorithm: sliding window log

Each plan allows at most `limit` requests in any rolling `window_seconds` window. For each
client we keep the timestamps (integer milliseconds from an injected clock) of its *accepted*
requests. A request at time `now` is allowed when fewer than `limit` accepted requests are in
`(now - window, now]`, so a request made exactly one window after an earlier one no longer
counts that earlier one. Rejected requests are not recorded.

## Responses

| Situation | Status | Headers |
| --- | --- | --- |
| `/health`, `/ready` | downstream | none added |
| no / blank `X-Client-Id` | 401 | none |
| within quota | downstream | `X-RateLimit-Limit`, `X-RateLimit-Remaining` |
| over quota | 429 | the two above plus `Retry-After` |

`Retry-After` is a whole number of seconds until the client's next request would be accepted,
rounded up, and never `0`.

## Plans

Defined in `gateway/config.py` (`PLANS`). Clients are mapped to plans with
`GatewayConfig(client_plans={...})`; unmapped clients get `default_plan` (`free`). Client ids
are case-insensitive and surrounding whitespace is ignored.

## Layout

```
gateway/
  app.py         build_gateway(): wires store + limiter + middleware
  clock.py       SystemClock, ManualClock (tests drive time explicitly)
  config.py      Plan, PLANS, GatewayConfig
  limiter.py     SlidingWindowLimiter
  middleware.py  RateLimitMiddleware
  models.py      Request, Response, Decision
  store.py       InMemoryStore (per-client timestamp logs)
  utils.py       header and client-id helpers
tests/
```

## Running tests

```
pytest
```
