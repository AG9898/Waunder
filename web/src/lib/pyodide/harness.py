# Runs pytest over the practice workspace inside Pyodide and returns a JSON summary.
#
# Shared by the browser test runner (src/lib/pyodide/worker.ts, imported as ?raw) and the
# scenario validator (scripts/check-repo-tasks.mjs), so a scenario is validated in exactly
# the runtime the owner practises in. The caller writes the workspace under /work and, for
# grading, the hidden tests under /work/_hidden, then calls run_tests("visible"|"hidden").
import io
import json
import os
import sys

WORK = "/work"
HIDDEN = WORK + "/_hidden"

# Workspace files are rewritten between runs, often within the same second; a cached .pyc
# with a matching mtime would silently run stale code.
sys.dont_write_bytecode = True
os.environ["PYTHONDONTWRITEBYTECODE"] = "1"


def _purge_workspace_modules():
    for name, module in list(sys.modules.items()):
        path = getattr(module, "__file__", None) or ""
        if path.startswith(WORK + "/"):
            del sys.modules[name]
    import importlib

    importlib.invalidate_caches()


class _Collector:
    def __init__(self):
        self.tests = []

    def pytest_runtest_logreport(self, report):
        if report.when == "call" or report.outcome != "passed":
            if report.when != "call" and report.outcome == "passed":
                return
            outcome = report.outcome if report.when == "call" else ("error" if report.failed else report.outcome)
            self.tests.append(
                {
                    "nodeid": report.nodeid,
                    "outcome": outcome,
                    "message": str(report.longrepr)[-1500:] if report.failed else "",
                }
            )

    def pytest_collectreport(self, report):
        if report.failed:
            self.tests.append(
                {"nodeid": report.nodeid or "(collection)", "outcome": "error", "message": str(report.longrepr)[-1500:]}
            )


def run_tests(target):
    import pytest

    _purge_workspace_modules()
    os.chdir(WORK)
    if WORK not in sys.path:
        sys.path.insert(0, WORK)

    args = ["-q", "-p", "no:cacheprovider", "--rootdir", WORK, "--tb=short", "-o", "console_output_style=classic"]
    args += [HIDDEN] if target == "hidden" else ["--ignore", HIDDEN, WORK]

    collector = _Collector()
    buffer = io.StringIO()
    stdout, stderr = sys.stdout, sys.stderr
    sys.stdout = sys.stderr = buffer
    try:
        code = pytest.main(args, plugins=[collector])
    finally:
        sys.stdout, sys.stderr = stdout, stderr

    # De-duplicate (a test that fails in setup and teardown reports twice); first report wins.
    seen, tests = set(), []
    for test in collector.tests:
        if test["nodeid"] not in seen:
            seen.add(test["nodeid"])
            tests.append(test)
    return json.dumps({"exit_code": int(code), "tests": tests, "output": buffer.getvalue()[-30000:]})
