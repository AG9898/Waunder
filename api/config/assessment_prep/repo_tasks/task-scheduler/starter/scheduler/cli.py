"""A tiny scripting front end, used for demos and manual testing.

Each script line is one command::

    submit <name> [priority=N] [max_attempts=N] [id=X] [payload=TEXT]
    advance <seconds>
    run                    # run every job that is ready now
    status <job-id>
    dead                   # list dead letters

Lines starting with ``#`` and blank lines are ignored.
"""

from __future__ import annotations

import shlex
from collections.abc import Mapping

from scheduler.clock import FakeClock
from scheduler.scheduler import Handler, Scheduler


def _options(tokens: list[str]) -> dict[str, str]:
    options = {}
    for token in tokens:
        key, sep, value = token.partition("=")
        if not sep:
            raise ValueError(f"expected key=value, got {token!r}")
        options[key] = value
    return options


def simulate(script: str, handlers: Mapping[str, Handler], clock: FakeClock | None = None) -> list[str]:
    """Run *script* against a fresh scheduler and return the output lines."""
    clock = clock or FakeClock()
    scheduler = Scheduler(clock)
    for name, handler in handlers.items():
        scheduler.register(name, handler)

    out: list[str] = []
    for raw in script.splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        command, *args = shlex.split(line)
        if command == "submit":
            opts = _options(args[1:])
            job_id = scheduler.submit(
                args[0],
                opts.get("payload"),
                priority=int(opts.get("priority", 0)),
                max_attempts=int(opts.get("max_attempts", 3)),
                job_id=opts.get("id"),
            )
            out.append(f"submitted {job_id}")
        elif command == "advance":
            clock.advance(float(args[0]))
        elif command == "run":
            ran = scheduler.run_until_idle()
            out.append("ran " + (" ".join(ran) if ran else "-"))
        elif command == "status":
            status = scheduler.status(args[0])
            out.append(f"{status['id']} {status['state']} attempts={status['attempts']}")
        elif command == "dead":
            out.append("dead " + (" ".join(d.job_id for d in scheduler.dead_letters) or "-"))
        else:
            raise ValueError(f"unknown command {command!r}")
    return out
