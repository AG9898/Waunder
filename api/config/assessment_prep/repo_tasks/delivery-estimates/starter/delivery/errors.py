"""Exceptions raised by the estimation service."""


class EstimateError(Exception):
    """Base class for every error the estimator raises on bad input."""


class UnknownWarehouse(EstimateError):
    pass


class UnknownCarrierService(EstimateError):
    pass


class UnknownRegion(EstimateError):
    pass
