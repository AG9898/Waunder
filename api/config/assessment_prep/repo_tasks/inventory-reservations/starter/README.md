# Northwind stock reservations

When a shopper starts checkout, the storefront reserves the units in their cart so nobody else can
buy them. A reservation holds stock for a time-to-live (TTL, 15 minutes by default) and ends in
one of three ways:

- **committed**: the order was placed; the units leave the shelf (`on_hand` drops).
- **released**: the shopper removed the item or abandoned checkout; the units become available.
- **expired**: the TTL ran out; the units become available.

```
warehouse/
  reservations.py  ReservationService: reserve / release / commit / available
  sweeper.py       ExpirySweeper: scheduled bulk expiry
  jobs.py          JSON entry points for the scheduler and checkout API
  models.py        StockItem, Reservation, ReservationStatus
  store.py         in-memory store (same interface as the database-backed one)
  clock.py         Clock protocol, SystemClock, ManualClock, ensure_utc
  events.py        audit log of state changes
  errors.py        exceptions
tests/             visible test suite (pytest)
```

## Stock model

`StockItem.on_hand` is the shelf count and `StockItem.reserved` the part of it held by active
reservations; `available = on_hand - reserved`. Invariant: `0 <= reserved <= on_hand` at all
times, so `available` can never exceed `on_hand`.

## Reservation lifecycle

- A reservation created at `t` with TTL `d` has `expires_at = t + d`. **It holds stock up to but
  not including `expires_at`**: at the instant `expires_at` it is expired, and from then on it
  cannot be committed.
- The service expires lapsed reservations lazily whenever it touches a SKU, and the
  `ExpirySweeper` expires all of them on a schedule. Both use the same rule.
- `release()` returns the number of units given back to stock. Releasing a reservation that is
  already released **or expired** gives nothing back and returns `0`; its status does not change.
  Releasing a committed reservation raises `ReservationStateError`.
- `commit()` on an expired reservation raises `ReservationExpired`; on a released or committed one,
  `ReservationStateError`.

## Time

All components take a `Clock`; nothing reads the wall clock directly. Every datetime stored by the
package is timezone-aware UTC. Timestamps that arrive **without an offset** (older scheduler jobs
still send them) are **UTC**; timestamps with an offset are converted to UTC. `clock.ensure_utc()`
implements that rule.

## Running the tests

```
pytest
```
