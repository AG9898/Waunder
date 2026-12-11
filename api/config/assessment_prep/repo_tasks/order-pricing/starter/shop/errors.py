"""Exceptions raised by the pricing service.

Every error the checkout API can show a shopper derives from :class:`PricingError`, so the
request handler can catch one type and turn it into a 4xx response.
"""


class PricingError(Exception):
    """Base class for errors that should be reported back to the shopper."""


class UnknownProduct(PricingError):
    """The cart references a SKU that is not in the catalog."""


class UnknownRegion(PricingError):
    """No tax rate is configured for the shipping region."""


class InvalidCoupon(PricingError):
    """A coupon code does not exist, has expired, or its minimum spend is not met."""


class CouponStackingError(PricingError):
    """The combination of coupon codes is not allowed (see README, "Coupon stacking")."""
