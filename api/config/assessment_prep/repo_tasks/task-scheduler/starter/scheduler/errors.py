"""Exceptions raised by, or understood by, the scheduler."""


class SchedulerError(Exception):
    """Base class for scheduler errors."""


class UnknownHandlerError(SchedulerError, KeyError):
    """A job was submitted for a handler name that was never registered."""


class UnknownJobError(SchedulerError, KeyError):
    """A job id that the scheduler has never seen."""


class DuplicateJobError(SchedulerError, ValueError):
    """A caller-supplied job id is already in use."""


class PermanentJobError(Exception):
    """Raised by a handler to say retrying cannot help (bad input, revoked account, ...).

    The job is dead-lettered immediately, whatever attempts it has left.
    """
