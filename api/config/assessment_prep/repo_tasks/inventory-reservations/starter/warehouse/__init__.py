"""Stock reservations for the Northwind Supply fulfilment platform.

Checkout reserves units with :class:`warehouse.reservations.ReservationService`; reservations hold
stock for a time-to-live and are either committed (the order shipped), released (the shopper
abandoned checkout) or expired (by the service itself or the nightly
:class:`warehouse.sweeper.ExpirySweeper`).
"""

from warehouse.reservations import ReservationService
from warehouse.sweeper import ExpirySweeper

__all__ = ["ExpirySweeper", "ReservationService"]
