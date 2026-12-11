/**
 * Pure helpers for the AI-assisted repository task screens (`components/prep/repo-task-*`).
 * Scoring and the secret behaviour notes live in Rails; these only arrange what is on screen.
 */
import { RunnerStoppedError, type TestOutcome, type TestRun } from "./pyodide/runner";

/** The pseudo-file that shows the task prompt in the file list. */
export const TASK_TAB = "TASK";

/** How often a graded attempt re-reads itself while its written review is being produced. */
export const REVIEW_POLL_MS = 4000;
/** Stop polling a review that has not arrived after this long (the job may have died). */
export const REVIEW_POLL_GIVE_UP_MS = 5 * 60 * 1000;

/** Poll interval for an attempt query: only while a graded repository task awaits its review. */
export function reviewPollInterval(
  attempt: { repo_result: { review: { status: string } } | null; completed_at: string } | undefined,
  nowMs: number,
): number | false {
  if (attempt?.repo_result?.review.status !== "pending") return false;
  const completed = Date.parse(attempt.completed_at);
  if (Number.isFinite(completed) && nowMs - completed > REVIEW_POLL_GIVE_UP_MS) return false;
  return REVIEW_POLL_MS;
}

export const DIFFICULTY_LABELS: Record<string, string> = {
  easy: "Warm-up",
  medium: "Medium",
  hard: "Hard",
};

export const MODE_LABELS: Record<string, string> = {
  read_only: "Chat-only assistant",
  edit: "Editing assistant",
};

export function isTestPath(path: string): boolean {
  return (
    /(^|\/)tests?\//.test(path) || /(^|\/)test_[^/]*\.py$/.test(path) || /conftest\.py$/.test(path)
  );
}

/** README first, then source files, then tests; alphabetical within each group. */
export function sortFilePaths(paths: string[]): string[] {
  const rank = (path: string) => (/^readme/i.test(path) ? 0 : isTestPath(path) ? 2 : 1);
  return [...paths].sort((a, b) => rank(a) - rank(b) || a.localeCompare(b));
}

/** The file to open first: the first source file, else whatever comes first. */
export function firstSourceFile(paths: string[]): string {
  const sorted = sortFilePaths(paths);
  return sorted.find((path) => path.endsWith(".py") && !isTestPath(path)) ?? sorted[0] ?? "";
}

export interface RunSummary {
  passed: number;
  failed: number;
  total: number;
}

export function summarizeRun(run: Pick<TestRun, "tests">): RunSummary {
  const passed = run.tests.filter((t) => t.outcome === "passed").length;
  return { passed, failed: run.tests.length - passed, total: run.tests.length };
}

/** `tests/test_x.py::test_y[case]` → `test_y[case]`, with the file in `where`. */
export function splitNodeId(nodeid: string): { name: string; where: string } {
  const parts = nodeid.split("::");
  const name = parts.length > 1 ? parts.slice(1).join("::") : nodeid;
  return { name, where: parts.length > 1 ? (parts[0] ?? "") : "" };
}

/**
 * What to report when the grading run itself fails. A run that hit the time budget is the
 * candidate's code looping: it is graded (as an uncollectable suite, so 0) exactly as a real
 * grader's timeout would be. A failure to load Python is the browser's, not the code's, so
 * the caller offers another attempt instead of grading.
 */
export function gradingFailure(error: unknown): { gradable: boolean; outcome: TestOutcome[] } {
  const message = error instanceof Error ? error.message : String(error);
  const gradable =
    !(error instanceof RunnerStoppedError) && !/could not load python/i.test(message);
  return { gradable, outcome: [{ nodeid: "(test run)", outcome: "error", message }] };
}

export type RichSegment =
  { kind: "text"; text: string } | { kind: "code"; text: string; lang: string };

/** Splits assistant Markdown into prose and fenced code blocks; nothing else is interpreted. */
export function splitFences(markdown: string): RichSegment[] {
  const segments: RichSegment[] = [];
  const fence = /```([\w+-]*)[^\n]*\n([\s\S]*?)(?:```|$)/g;
  let last = 0;
  for (const match of markdown.matchAll(fence)) {
    const before = markdown.slice(last, match.index);
    if (before.trim()) segments.push({ kind: "text", text: before.trim() });
    segments.push({
      kind: "code",
      lang: match[1] ?? "",
      text: (match[2] ?? "").replace(/\n$/, ""),
    });
    last = match.index + match[0].length;
  }
  const rest = markdown.slice(last);
  if (rest.trim()) segments.push({ kind: "text", text: rest.trim() });
  return segments;
}

/** Diff line → CSS modifier for the review's diff view. */
export function diffLineKind(line: string): "hunk" | "add" | "del" | "ctx" {
  if (line.startsWith("@@")) return "hunk";
  if (line.startsWith("+")) return "add";
  if (line.startsWith("-")) return "del";
  return "ctx";
}
