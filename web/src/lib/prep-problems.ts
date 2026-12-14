/**
 * Display helpers for the coding-practice checklist (`/prep/problems`). Rails owns the list
 * (config/assessment_prep/blind75.yml), the statuses it accepts and the summary counts; these
 * only label them and find one problem in the payload.
 */
import type { PrepProblem, PrepProblems } from "../api/schemas";

/** The statuses `PrepProblemNote::STATUSES` accepts, in the order the select offers them. */
export const PROBLEM_STATUSES = ["not_started", "attempted", "solved", "review"] as const;

export const PROBLEM_STATUS_LABELS: Record<string, string> = {
  not_started: "Not started",
  attempted: "Attempted",
  solved: "Solved",
  review: "Review again",
};

export const PROBLEM_DIFFICULTIES = ["easy", "medium", "hard"] as const;

export const PROBLEM_DIFFICULTY_LABELS: Record<string, string> = {
  easy: "Easy",
  medium: "Medium",
  hard: "Hard",
};

export const PROBLEM_AUTOSAVE_MS = 1500;

/** Every problem in the payload, Blind 75 first in list order, then the owner's own. */
export function allProblems(data: PrepProblems): PrepProblem[] {
  return [...data.categories.flatMap((category) => category.problems), ...data.custom];
}

export function findProblem(data: PrepProblems, slug: string): PrepProblem | undefined {
  return allProblems(data).find((problem) => problem.slug === slug);
}

/** `3/8` solved within one category or group. */
export function solvedLabel(problems: PrepProblem[]): string {
  const solved = problems.filter((problem) => problem.status === "solved").length;
  return `${solved}/${problems.length}`;
}

/** Solved share of a total as a whole percentage, for the progress bar. */
export function solvedPercent(solved: number, total: number): number {
  return total > 0 ? Math.round((solved / total) * 100) : 0;
}
