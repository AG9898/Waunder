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


# --- Scratch runs (the Blind 75 solution editor) -------------------------------------------
#
# run_script() is the checklist's "Run" button: it executes one standalone snippet -- the
# owner's solution plus whatever they typed in the scratch pad -- and reports what it printed
# and how it failed. Unlike run_tests() there is no workspace and no pytest; the snippet is
# compiled first so a syntax error is reported as such before anything executes, which is the
# "does this even compile" half of the button.
SCRIPT_NAME = "solution.py"
MAX_OUTPUT = 20000

# What an online judge has already imported for you. It runs into the snippet's namespace as a
# separate unit rather than being prepended to the source, so a traceback still points at the
# line the owner actually wrote.
SCRATCH_PREAMBLE = """
from typing import *
import bisect, collections, functools, heapq, itertools, math, random, re, string
from collections import Counter, defaultdict, deque, OrderedDict
from functools import cache, lru_cache
from heapq import heapify, heappop, heappush


class ListNode:
    def __init__(self, val=0, next=None):
        self.val, self.next = val, next

    def __repr__(self):
        out, seen, node = [], set(), self
        while node is not None and id(node) not in seen:
            seen.add(id(node))
            out.append(repr(node.val))
            node = node.next
        return " -> ".join(out) + (" -> ..." if node is not None else "")


class TreeNode:
    def __init__(self, val=0, left=None, right=None):
        self.val, self.left, self.right = val, left, right

    def __repr__(self):
        return f"TreeNode({self.val!r})"


def make_list(values):
    # A linked list from a Python list, as the judge builds one.
    head = None
    for value in reversed(list(values)):
        head = ListNode(value, head)
    return head


def read_list(node, limit=10000):
    # A linked list back to a Python list; stops at `limit` so a cycle cannot hang a check.
    out = []
    while node is not None and len(out) < limit:
        out.append(node.val)
        node = node.next
    return out


def make_cycle(values, pos):
    # A linked list whose tail points back at index `pos`; -1 for no cycle.
    head = make_list(values)
    if pos < 0 or head is None:
        return head
    target, tail = head, head
    for _ in range(pos):
        target = target.next
    while tail.next is not None:
        tail = tail.next
    tail.next = target
    return head


def make_tree(items):
    # A binary tree from LeetCode's level-order list, where None is a missing child.
    items = list(items)
    if not items or items[0] is None:
        return None
    root = TreeNode(items[0])
    queue, index = collections.deque([root]), 1
    while queue and index < len(items):
        node = queue.popleft()
        for side in ("left", "right"):
            if index >= len(items):
                break
            value = items[index]
            index += 1
            if value is None:
                continue
            child = TreeNode(value)
            setattr(node, side, child)
            queue.append(child)
    return root


def read_tree(root):
    # A binary tree back to LeetCode's level-order list, with trailing Nones trimmed.
    out, queue = [], collections.deque([root])
    while queue:
        node = queue.popleft()
        if node is None:
            out.append(None)
            continue
        out.append(node.val)
        queue.append(node.left)
        queue.append(node.right)
    while out and out[-1] is None:
        out.pop()
    return out


class Node:
    # The adjacency-list node LeetCode's graph problems hand you.
    def __init__(self, val=0, neighbors=None):
        self.val, self.neighbors = val, neighbors if neighbors is not None else []

    def __repr__(self):
        return f"Node({self.val!r})"


def make_graph(adjacency):
    # A graph from LeetCode's 1-indexed adjacency list; returns the first node, or None.
    if not adjacency:
        return None
    nodes = [Node(i + 1) for i in range(len(adjacency))]
    for node, neighbors in zip(nodes, adjacency):
        node.neighbors = [nodes[n - 1] for n in neighbors]
    return nodes[0]


def read_graph(node):
    # A graph back to that adjacency list, by walking from `node`.
    if node is None:
        return []
    seen, queue = {node.val: node}, collections.deque([node])
    while queue:
        current = queue.popleft()
        for neighbor in current.neighbors:
            if neighbor.val not in seen:
                seen[neighbor.val] = neighbor
                queue.append(neighbor)
    return [sorted(n.val for n in seen[val].neighbors) for val in sorted(seen)]


def mutate(obj, call):
    # Run `call(obj)` for its side effect and hand `obj` back: a problem solved in place.
    call(obj)
    return obj
"""


def _eval_cases(namespace, cases, buffer):
    """Evaluate each check line on its own, timed, and judge it the way a judge would.

    A line that evaluates to exactly True passed and one that evaluates to exactly False
    failed; anything else is not a claim about correctness, so it is reported as the value it
    produced (that is how `print(...)` and a bare call still work here). Each line is timed on
    its own with perf_counter, which is what makes the per-case runtime meaningful -- Pyodide
    has no process clock to borrow.
    """
    import time
    import traceback

    results = []
    for source in cases:
        started = time.perf_counter()
        before = buffer.tell()
        try:
            value = eval(compile(source, SCRIPT_NAME, "eval"), namespace)
            outcome = "passed" if value is True else "failed" if value is False else "value"
            detail = "" if value is True else repr(value)
        except BaseException as exc:  # noqa: BLE001 - a raising case is a failing case
            outcome = "error"
            detail = "".join(traceback.format_exception_only(type(exc), exc)).strip()
        elapsed_ms = (time.perf_counter() - started) * 1000
        buffer.seek(0, 2)
        printed = buffer.getvalue()[before:]
        results.append(
            {
                "source": source,
                "outcome": outcome,
                "detail": detail[:2000],
                "output": printed[-2000:],
                "ms": round(elapsed_ms, 3),
            }
        )
    return results


def run_script(code, cases=None):
    import time
    import traceback

    buffer = io.StringIO()
    stdout, stderr = sys.stdout, sys.stderr
    error = ""
    ok = True
    started = time.monotonic()
    try:
        compiled = compile(code, SCRIPT_NAME, "exec")
    except SyntaxError as exc:
        # A syntax error has no traceback worth showing: the caret line is the whole story.
        return json.dumps(
            {
                "ok": False,
                "output": "",
                "error": "".join(traceback.format_exception_only(type(exc), exc)).strip(),
                "duration_ms": 0,
                "cases": [],
            }
        )

    namespace = {"__name__": "__main__", "__file__": SCRIPT_NAME}
    exec(compile(SCRATCH_PREAMBLE, "<preamble>", "exec"), namespace)
    results = []
    sys.stdout = sys.stderr = buffer
    try:
        exec(compiled, namespace)
        results = _eval_cases(namespace, cases or [], buffer)
    except SystemExit:
        pass
    except BaseException as exc:  # noqa: BLE001 - the point is to report anything the code raises
        ok = False
        frames = traceback.extract_tb(exc.__traceback__)
        # Drop this function's own frame so the first line the owner sees is their code.
        shown = [f for f in frames if f.filename == SCRIPT_NAME] or frames[1:]
        error = "".join(
            ["Traceback (most recent call last):\n"]
            + traceback.format_list(shown)
            + traceback.format_exception_only(type(exc), exc)
        ).rstrip()
    finally:
        sys.stdout, sys.stderr = stdout, stderr

    return json.dumps(
        {
            "ok": ok and all(r["outcome"] != "error" for r in results),
            "output": buffer.getvalue()[-MAX_OUTPUT:],
            "error": error[-MAX_OUTPUT:],
            "duration_ms": int((time.monotonic() - started) * 1000),
            "cases": results,
        }
    )
