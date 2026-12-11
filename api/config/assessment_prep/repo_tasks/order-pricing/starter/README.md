# Brightcart checkout pricing

This package prices a shopper's cart at checkout. Given a cart, a shipping region, any coupon
codes and a shipping method, `PricingService.quote()` returns a `Quote` with the full breakdown
the checkout page shows.

```
shop/
  pricing.py    PricingService: orchestrates a quote
  discounts.py  line pricing and bulk (line-item) discounts
  coupons.py    coupon lookup, validation, stacking and application
  tax.py        sales tax by region
  shipping.py   shipping rates and the free-shipping threshold
  money.py      Decimal helpers (coercion, rounding, formatting)
  models.py     dataclasses: Product, Cart, Coupon, Quote, ...
  catalog.py    in-memory product repository
  errors.py     exceptions shown to shoppers
  cli.py        JSON request handler used by the checkout API
tests/          visible test suite (pytest)
```

## Pricing rules

A quote is computed in this order:

1. **Lines.** Each line is `unit_price × quantity` (the *gross*). The sum of all gross amounts is
   the `items_subtotal`.
2. **Bulk discounts.** A product may define `bulk_min_quantity` and `bulk_percent`; a line with
   at least that many units gets `bulk_percent`% off the line. Their sum is `line_discounts`.
3. **Coupons** are applied to `items_subtotal - line_discounts` (see *Coupon stacking*). Their sum
   is `coupon_discount`. The result is the `merchandise_total`, which never goes below zero.
4. **Shipping.** Standard shipping costs $5.99 and is **free when the merchandise total — the
   amount after all discounts and coupons, before tax — is at least $50.00**. Express shipping
   costs $14.99 and is never free.
5. **Tax** is charged on the merchandise total at the region's rate (`tax.py`). Shipping is not
   taxed.
6. `total = merchandise_total + shipping + tax`.

### Rounding

All money is `decimal.Decimal`. Every computed amount (bulk discounts, percentage coupons, tax) is
rounded to the cent **half-up**: an exact half cent always rounds away from zero
(`$0.125 → $0.13`). This matches the finance team's ledger, and quotes must reconcile with it to
the cent.

### Coupon stacking

- A shopper may use **at most one percentage coupon and at most one fixed-amount coupon** on an
  order. Two coupons of the same kind raise `CouponStackingError`.
- **Percentage coupons are applied first**, to the subtotal after bulk discounts; fixed-amount
  coupons are then subtracted from what remains. The order the shopper typed the codes in does
  not matter.
- A fixed-amount coupon can reduce the merchandise total to zero but not below it.
- Codes are case-insensitive. Entering the same code twice applies it once.
- A coupon's minimum spend is checked against the subtotal after bulk discounts. A coupon is valid
  up to and including its `expires_on` date.
- `Quote.applied_coupons` lists the applied codes in the order they were applied.

## Running the tests

```
pytest
```
