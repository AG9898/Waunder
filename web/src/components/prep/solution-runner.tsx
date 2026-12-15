/**
 * The checklist's Run button: executes the saved solution in Pyodide, in a worker, then
 * evaluates each check the owner typed — one per line — against it, timing each separately.
 * Nothing is sent to Rails and nothing is graded; this is the "does it compile, is it right on
 * my cases, how long did it take" loop that otherwise means switching to LeetCode.
 *
 * A check that evaluates to exactly True passed and exactly False failed. Anything else is not
 * a claim about correctness, so it is reported as the value it produced — which is how a bare
 * `print(…)` or a bare call still works here.
 *
 * It takes a `PythonRunner` rather than making one so tests can substitute a fake: jsdom has
 * no Worker. The scratch pad is kept in localStorage per problem, so leaving the screen and
 * coming back does not cost the cases that were typed out.
 */
import { useCallback, useEffect, useRef, useState } from "react";

import type { PythonRunner, ScriptRun } from "../../lib/pyodide/runner";
import { createWorkerRunner } from "../../lib/pyodide/runner";
import { caseTally, formatMs } from "../../lib/prep-run";
import { seedChecks } from "../../lib/prep-checks";
import { scratchKey, splitCases } from "../../lib/python-format";

type RunState =
  | { phase: "idle" }
  | { phase: "running" }
  | { phase: "done"; run: ScriptRun }
  | { phase: "failed"; message: string };

const CASE_LABELS: Record<string, string> = {
  passed: "Pass",
  failed: "Fail",
  error: "Error",
  value: "→",
};

/**
 * The scratch pad's starting contents: whatever the owner last typed for this problem, or
 * failing that the problem's own default checks, so Run is ready to press without typing
 * anything.
 *
 * A *blank* saved pad counts as nothing saved, for two reasons. Before defaults existed this
 * component persisted from an effect that also ran on mount, so every problem the owner had
 * ever opened holds an empty string — honouring those would hide the defaults on exactly the
 * problems they use most. And a pad cleared to nothing carries no instruction worth keeping:
 * the checks are one Run away either way, whereas an empty box teaches nothing. Anything the
 * owner actually typed is kept untouched.
 */
function readScratch(slug: string, checks: readonly string[], solution: string): string {
  let saved: string | null;
  try {
    saved = window.localStorage.getItem(scratchKey(slug));
  } catch {
    saved = null; // A browser with site data blocked still gets a working, forgetful scratch pad.
  }
  return saved !== null && saved.trim() !== "" ? saved : seedChecks(checks, solution);
}

function saveScratch(slug: string, scratch: string): void {
  try {
    window.localStorage.setItem(scratchKey(slug), scratch);
  } catch {
    // Nothing to do: the pad still works for this visit.
  }
}

export function SolutionRunner({
  slug,
  solution,
  checks = [],
  makeRunner = createWorkerRunner,
}: {
  slug: string;
  solution: string;
  checks?: readonly string[];
  makeRunner?: () => PythonRunner;
}) {
  const [scratch, setScratch] = useState(() => readScratch(slug, checks, solution));
  const [state, setState] = useState<RunState>({ phase: "idle" });
  const runner = useRef<PythonRunner | null>(null);

  useEffect(() => {
    const made = makeRunner();
    runner.current = made;
    return () => {
      made.dispose();
      runner.current = null;
    };
  }, [makeRunner]);

  // Saving happens on an edit, never on mount: an effect over `scratch` also fires on the
  // first render, which is what wrote an empty pad for every problem before defaults existed.
  const editScratch = useCallback(
    (next: string) => {
      setScratch(next);
      saveScratch(slug, next);
    },
    [slug],
  );

  const run = useCallback(async () => {
    const active = runner.current;
    if (active === null) return;
    setState({ phase: "running" });
    // Python loads on the first run (~10 MB from its CDN, then the browser's cache), which is
    // why the button says "Starting Python…" rather than appearing stuck.
    try {
      const result = await active.exec(solution, splitCases(scratch));
      setState({ phase: "done", run: result });
    } catch (error) {
      setState({ phase: "failed", message: error instanceof Error ? error.message : String(error) });
    }
  }, [solution, scratch]);

  const busy = state.phase === "running";

  return (
    <section className="prep-run">
      <div className="prep-run-head">
        <h2 className="prep-subhead" id="prep-run-label">
          Run it
        </h2>
        <button
          type="button"
          className="repo-run"
          disabled={busy || solution.trim() === ""}
          onClick={() => void run()}
        >
          {busy ? "Running…" : "Run"}
        </button>
      </div>
      <p className="prep-run-note">
        One check per line, each timed on its own. A line that comes out <code>True</code>{" "}
        passed. Runs in this tab, never on a server. The judge&rsquo;s imports are already in
        scope, along with <code>make_list</code>/<code>read_list</code>,{" "}
        <code>make_tree</code>/<code>read_tree</code>, <code>make_graph</code>/
        <code>read_graph</code> and <code>mutate(obj, call)</code> for a problem solved in place.
      </p>
      <textarea
        className="prep-run-scratch"
        aria-labelledby="prep-run-label"
        rows={4}
        spellCheck={false}
        value={scratch}
        // Only a problem with no default checks reaches this — the owner's own, which has no
        // bank entry — so the example names no particular method.
        placeholder={"Solution().solve(example) == expected\nSolution().solve(edge_case) == 0"}
        onChange={(event) => editScratch(event.target.value)}
      />
      <RunOutput state={state} />
    </section>
  );
}

function RunOutput({ state }: { state: RunState }) {
  if (state.phase === "idle") return null;
  if (state.phase === "running") {
    return (
      <p className="prep-run-status" aria-live="polite">
        Starting Python and running your code…
      </p>
    );
  }
  if (state.phase === "failed") {
    return (
      <p className="prep-error" role="alert">
        {state.message}
      </p>
    );
  }

  const { ok, output, error, duration_ms: ms, cases } = state.run;
  const { checks, passed } = caseTally(cases);

  return (
    <div className="prep-run-result" aria-live="polite">
      <p className={`prep-run-status prep-run-status--${ok ? "ok" : "error"}`}>
        {error !== ""
          ? "Your code raised an error"
          : checks === 0
            ? `Ran in ${ms} ms — add a check above to test it`
            : `${passed}/${checks} checks passed in ${ms} ms`}
      </p>
      {cases.length > 0 ? (
        <ol className="prep-cases">
          {cases.map((item, index) => (
            <li key={index} className={`prep-case prep-case--${item.outcome}`}>
              <code className="prep-case-source">{item.source}</code>
              <span className="prep-case-mark">{CASE_LABELS[item.outcome] ?? item.outcome}</span>
              <span className="prep-case-ms">{formatMs(item.ms)}</span>
              {item.detail !== "" ? (
                <span className="prep-case-detail">{item.detail}</span>
              ) : null}
              {item.output !== "" ? (
                <pre className="prep-case-output">
                  <code>{item.output.trimEnd()}</code>
                </pre>
              ) : null}
            </li>
          ))}
        </ol>
      ) : null}
      {output !== "" && cases.length === 0 ? (
        <pre className="repo-code prep-run-output">
          <code>{output}</code>
        </pre>
      ) : null}
      {error !== "" ? (
        <pre className="repo-code prep-run-error">
          <code>{error}</code>
        </pre>
      ) : null}
    </div>
  );
}
