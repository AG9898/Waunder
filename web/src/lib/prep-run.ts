/**
 * Pure helpers for the checklist's Run panel (`components/prep/solution-runner`). The judging
 * itself happens in Python (`lib/pyodide/harness.py`); these only present what came back.
 */
import type { ScriptCase } from "./pyodide/runner";

/** Sub-millisecond cases are the norm here, so a flat "0 ms" would hide every difference. */
export function formatMs(ms: number): string {
  if (ms >= 100) return `${Math.round(ms)} ms`;
  if (ms >= 1) return `${ms.toFixed(1)} ms`;
  return `${ms.toFixed(3)} ms`;
}

/**
 * The headline: how many checks were claims about correctness, and how many held. A `value`
 * case (a bare `print(…)`, a bare call) claims nothing, so it is not counted either way.
 */
export function caseTally(cases: ScriptCase[]): { checks: number; passed: number } {
  const checks = cases.filter((c) => c.outcome !== "value");
  return { checks: checks.length, passed: checks.filter((c) => c.outcome === "passed").length };
}
