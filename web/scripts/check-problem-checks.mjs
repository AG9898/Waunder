#!/usr/bin/env node
// Validates the Blind 75 default checks in api/config/assessment_prep/blind75.yml by running
// them in Pyodide under Node — the same Python runtime and harness the browser's Run panel uses.
//
//   node scripts/check-problem-checks.mjs                    structure only
//   node scripts/check-problem-checks.mjs --references DIR    also run them against an answer key
//   node scripts/check-problem-checks.mjs --checks FILE.json   check checks not yet in the bank
//   node scripts/check-problem-checks.mjs --references DIR two-sum   ...for some problems
//
// Without --references it checks structure: every problem has at least two checks, each is a
// single valid Python *expression* (so the runner can time it on its own), and none of them is
// a solution in disguise. That is all this repository can check, because it deliberately ships
// no answer key — the bank is config for someone practising blind.
//
// With --references DIR it also runs each problem's checks against DIR/<slug>.py and requires
// every one to pass, which is the only way to know an expected value is right. Keep that
// directory outside the repository; it is the answer key the owner is practising without.
import { existsSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { execFileSync } from "node:child_process";
import { loadPyodide } from "pyodide";
// The bank is read through Ruby's own YAML, the way Rails reads it, so this check cannot
// disagree with the app about what the file says (an unquoted `": "` has bitten us before).
// web/ has no YAML dependency, and adding one to a dev script is not worth it.

const here = fileURLToPath(new URL(".", import.meta.url));
const BANK = join(here, "..", "..", "api", "config", "assessment_prep", "blind75.yml");
const HARNESS = join(here, "..", "src", "lib", "pyodide", "harness.py");

const argv = process.argv.slice(2);
const refIndex = argv.indexOf("--references");
const references = refIndex === -1 ? null : argv[refIndex + 1];
const checksIndex = argv.indexOf("--checks");
// An overlay of slug -> [check, ...], for validating authored checks before they land in the
// bank (several authors can then work at once without touching one YAML file).
const overlay = checksIndex === -1 ? {} : JSON.parse(readFileSync(argv[checksIndex + 1], "utf8"));
// A flag's value is not a slug. Guard on the flag being present: with refIndex === -1,
// `i !== refIndex + 1` would silently drop argv[0], the first slug asked for.
const flagValues = new Set([refIndex, checksIndex].filter((i) => i !== -1).map((i) => i + 1));
const only = new Set(argv.filter((a, i) => !a.startsWith("--") && !flagValues.has(i)));

const bank = JSON.parse(
  execFileSync("ruby", ["-ryaml", "-rjson", "-e", "print YAML.safe_load(ARGF.read).to_json", BANK], {
    encoding: "utf8",
  }),
);
const problems = bank.categories
  .flatMap((category) => category.problems)
  .filter((problem) => only.size === 0 || only.has(problem.slug))
  .filter((problem) => Object.keys(overlay).length === 0 || problem.slug in overlay);

const py = await loadPyodide();
py.runPython(readFileSync(HARNESS, "utf8"));
py.runPython(`
import json
def _expression_errors(checks):
    out = []
    for check in checks:
        try:
            compile(check, "<check>", "eval")
        except SyntaxError as exc:
            out.append(f"{check} -> {type(exc).__name__}: {exc.msg}")
    return json.dumps(out)
`);
const expressionErrors = py.globals.get("_expression_errors");

let failed = 0;
const note = (slug, problems_) => {
  if (problems_.length === 0) return;
  failed += 1;
  console.log(`FAIL ${slug}`);
  for (const line of problems_) console.log(`       ${line}`);
};

for (const problem of problems) {
  const checks = overlay[problem.slug] ?? problem.checks ?? [];
  const errors = [];

  if (checks.length < 2) errors.push(`only ${checks.length} check(s); at least two are needed`);
  for (const check of checks) {
    if (typeof check !== "string" || check.trim() === "") errors.push(`empty check`);
    else if (check.includes("\n")) errors.push(`spans lines: ${check}`);
    // No keyword scan here: compiling in eval mode below already rejects every statement
    // exactly, and a regex cannot tell the keyword `def` from the string 'def'.
  }
  if (checks.length > 0) errors.push(...JSON.parse(expressionErrors(checks)));

  let ran = "";
  if (errors.length === 0 && references) {
    const path = join(references, `${problem.slug}.py`);
    if (!existsSync(path)) {
      errors.push(`no reference at ${path}`);
    } else {
      const source = readFileSync(path, "utf8");
      // run_script already returns JSON; wrapping it in json.dumps would yield a *string*,
      // every field would read as undefined, and every problem would pass without running.
      const run = JSON.parse(
        py.runPython(`run_script(${JSON.stringify(source)}, ${JSON.stringify(checks)})`),
      );
      if (typeof run !== "object" || run === null || !Array.isArray(run.cases)) {
        errors.push(`harness returned no cases: ${JSON.stringify(run).slice(0, 120)}`);
      }
      if (run.ok === false && run.error) errors.push(`reference did not run: ${run.error.split("\n").pop()}`);
      run.cases?.forEach((c, i) => {
        if (c.outcome !== "passed") errors.push(`check ${i + 1} ${c.outcome}: ${checks[i]} -> ${c.detail}`);
      });
      ran = ` (${run.cases?.length ?? 0} run)`;
    }
  }

  if (errors.length === 0) console.log(`ok   ${problem.slug}: ${checks.length} check(s)${ran}`);
  note(problem.slug, errors);
}

console.log(
  failed === 0
    ? `\nall ${problems.length} problem(s) passed${references ? " against the answer key" : " (structure only)"}`
    : `\n${failed} of ${problems.length} problem(s) failed`,
);
process.exit(failed === 0 ? 0 : 1);
