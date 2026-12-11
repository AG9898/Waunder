#!/usr/bin/env node
// Validates the AI-assisted repository-task scenarios in api/config/assessment_prep/repo_tasks/
// by running them in Pyodide under Node, the same Python runtime and harness the browser uses.
//
//   node scripts/check-repo-tasks.mjs            check every scenario
//   node scripts/check-repo-tasks.mjs <slug>...  check some
//
// Per scenario it checks:
//   starter: at least one visible test fails; every behaviour (b1..bN) has at least one
//            failing hidden test; every hidden regression test passes;
//   reference overlaid on starter: every visible and hidden test passes;
//   every hidden test is named test_bN_* or test_regression_* and every bN is declared;
//   each run finishes inside the browser runner's 30s budget.
import { readFileSync, readdirSync, statSync, existsSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { loadPyodide } from "pyodide";

const here = fileURLToPath(new URL(".", import.meta.url));
const ROOT = join(here, "..", "..", "api", "config", "assessment_prep", "repo_tasks");
const HARNESS = readFileSync(join(here, "..", "src", "lib", "pyodide", "harness.py"), "utf8");
const BUDGET_MS = 30_000;

function walk(dir) {
  if (!existsSync(dir)) return {};
  const out = {};
  for (const entry of readdirSync(dir)) {
    const path = join(dir, entry);
    if (entry === "__pycache__") continue;
    if (statSync(path).isDirectory())
      Object.assign(
        out,
        Object.fromEntries(Object.entries(walk(path)).map(([k, v]) => [`${entry}/${k}`, v])),
      );
    else out[entry] = readFileSync(path, "utf8");
  }
  return out;
}

function behaviourIds(taskYml) {
  return [...taskYml.matchAll(/^\s*-\s*id:\s*(b\d+)\s*$/gm)].map((m) => m[1]);
}

const py = await loadPyodide();
await py.loadPackage("pytest");
py.runPython(HARNESS);

function writeWorkspace(files, hidden) {
  py.runPython(
    `import shutil, os\nshutil.rmtree("/work", ignore_errors=True)\nos.makedirs("/work/_hidden")`,
  );
  for (const [path, text] of Object.entries(files)) {
    const full = `/work/${path}`;
    py.FS.mkdirTree(full.slice(0, full.lastIndexOf("/")));
    py.FS.writeFile(full, text);
  }
  for (const [path, text] of Object.entries(hidden))
    py.FS.writeFile(`/work/_hidden/${path.split("/").pop()}`, text);
}

function run(target) {
  const started = Date.now();
  const result = JSON.parse(py.runPython(`run_tests(${JSON.stringify(target)})`));
  result.ms = Date.now() - started;
  return result;
}

const wanted = process.argv.slice(2);
const slugs = readdirSync(ROOT).filter(
  (s) => statSync(join(ROOT, s)).isDirectory() && (wanted.length === 0 || wanted.includes(s)),
);
let failed = 0;

for (const slug of slugs) {
  const dir = join(ROOT, slug);
  const problems = [];
  const taskYml = readFileSync(join(dir, "task.yml"), "utf8");
  const behaviours = behaviourIds(taskYml);
  const starter = walk(join(dir, "starter"));
  const hidden = walk(join(dir, "hidden"));
  const reference = walk(join(dir, "reference"));

  if (behaviours.length < 2) problems.push("task.yml declares fewer than 2 behaviours");
  for (const path of Object.keys(reference))
    if (!(path in starter)) problems.push(`reference/${path} has no starter counterpart`);

  writeWorkspace(starter, hidden);
  const sv = run("visible");
  const sh = run("hidden");
  if (!sv.tests.some((t) => t.outcome !== "passed"))
    problems.push("starter: no visible test fails");
  for (const t of sh.tests) {
    const name = t.nodeid.split("::").pop() ?? "";
    if (!/^test_(b\d+|regression)_/.test(name))
      problems.push(`hidden test ${t.nodeid} is not named test_bN_* or test_regression_*`);
    const b = name.match(/^test_(b\d+)_/)?.[1];
    if (b && !behaviours.includes(b))
      problems.push(`hidden test ${t.nodeid} targets undeclared ${b}`);
    if (name.startsWith("test_regression_") && t.outcome !== "passed")
      problems.push(`starter: regression ${t.nodeid} should pass but ${t.outcome}`);
  }
  for (const b of behaviours) {
    const bt = sh.tests.filter((t) => (t.nodeid.split("::").pop() ?? "").startsWith(`test_${b}_`));
    if (bt.length === 0) problems.push(`${b}: no hidden tests`);
    else if (!bt.some((t) => t.outcome !== "passed"))
      problems.push(`${b}: every hidden test already passes on the starter`);
  }

  writeWorkspace({ ...starter, ...reference }, hidden);
  const rv = run("visible");
  const rh = run("hidden");
  for (const t of [...rv.tests, ...rh.tests])
    if (t.outcome !== "passed")
      problems.push(`reference: ${t.nodeid} ${t.outcome}\n${t.message.slice(0, 400)}`);
  if (rv.tests.length === 0 || rh.tests.length === 0)
    problems.push("reference: no tests collected");
  for (const r of [sv, sh, rv, rh])
    if (r.ms > BUDGET_MS) problems.push(`a run took ${r.ms}ms (budget ${BUDGET_MS}ms)`);

  const summary = `${slug}: behaviours=${behaviours.length} files=${Object.keys(starter).length} visible=${sv.tests.length} (starter failing ${sv.tests.filter((t) => t.outcome !== "passed").length}) hidden=${sh.tests.length} (starter failing ${sh.tests.filter((t) => t.outcome !== "passed").length})`;
  if (problems.length) {
    failed += 1;
    console.log(`FAIL ${summary}\n  - ${problems.join("\n  - ")}`);
  } else console.log(`ok   ${summary}`);
}

console.log(failed ? `${failed} scenario(s) failed` : `all ${slugs.length} scenario(s) passed`);
process.exit(failed ? 1 : 0);
