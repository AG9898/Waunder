"""Reading a whole log (a string or any iterable of lines) into parsed entries."""

from __future__ import annotations

import logging
from collections.abc import Iterable
from dataclasses import dataclass, field

from logs.models import LogEntry
from logs.parser import MalformedLineError, parse_line

log = logging.getLogger(__name__)


@dataclass
class ParseResult:
    """Entries that parsed, and how many non-blank lines were skipped as malformed."""

    entries: list[LogEntry] = field(default_factory=list)
    skipped: int = 0

    @property
    def parsed(self) -> int:
        return len(self.entries)


def _lines(source: str | Iterable[str]) -> Iterable[str]:
    if isinstance(source, str):
        return source.splitlines()
    return source


def read_entries(source: str | Iterable[str]) -> ParseResult:
    """Parse every line of *source*.

    Blank lines and ``#`` comment lines are ignored and are not counted. A line that does
    not match the log format is skipped and counted in ``skipped``; parsing continues with
    the next line.
    """
    result = ParseResult()
    try:
        for raw in _lines(source):
            line = raw.strip()
            if not line or line.startswith("#"):
                continue
            result.entries.append(parse_line(line))
    except MalformedLineError as exc:
        result.skipped += 1
        log.debug("skipping malformed line: %s", exc)
    return result
