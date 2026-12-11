"""Exceptions raised by the reservation service."""


class InventoryError(Exception):
    """Base class for inventory errors."""


class UnknownSku(InventoryError):
    """No stock record exists for the SKU."""


class InsufficientStock(InventoryError):
    """Not enough unreserved units to satisfy a reservation."""

    def __init__(self, sku: str, requested: int, available: int) -> None:
        super().__init__(f"{sku}: requested {requested}, only {available} available")
        self.sku = sku
        self.requested = requested
        self.available = available


class ReservationNotFound(InventoryError):
    """No reservation has the given id."""


class ReservationExpired(InventoryError):
    """The reservation's hold has lapsed; the units are back in stock."""


class ReservationStateError(InventoryError):
    """The operation is not allowed in the reservation's current state."""
