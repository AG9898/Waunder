# delivery — promised delivery dates

Computes the ship date and promised delivery date shown at checkout, and the updated promise
once a parcel has been handed to the carrier.

## How an estimate is computed

1. **Cutoff.** `placed_at` (timezone-aware, usually UTC) is converted to the warehouse's local
   time. Orders placed at or after the warehouse's local cutoff are processed the next day.
2. **Processing day.** The first business day on or after that day.
3. **Ship date.** Processing day + the warehouse's `handling_days`, counted in business days.
   Handling days skip weekends and the **warehouse region's** holidays.
4. **Delivery date.** Ship date + the carrier service's transit days, counted in business days.
   Transit days skip weekends and the **destination region's** holidays.

"N business days after D" never counts D itself, even when D is a business day; with N = 0 the
result is the first business day on or after D. See `delivery/business_days.py`.

Re-estimates (`DeliveryEstimator.reestimate`) start from the actual carrier handover date,
which can be any day of the week, and only apply step 4.

Estimates are cached (`delivery/cache.py`), keyed on everything they depend on.

## Time zones

Regions are configured in `delivery/config.py` with an IANA zone and a fixed standard-time
offset. When the runtime has no tz database the fixed offset is used.

## Layout

```
delivery/
  api.py            JSON handlers (handle_estimate, handle_reestimate)
  business_days.py  business-day arithmetic
  cache.py          EstimateCache (LRU)
  catalog.py        lookups over config with domain errors
  config.py         regions, holidays, warehouses, carrier transit days
  errors.py
  models.py         Order, QuoteKey, Estimate
  service.py        DeliveryEstimator
  timeutils.py      zone_for, to_local, parse_timestamp
tests/
```

## Running tests

```
pytest
```
