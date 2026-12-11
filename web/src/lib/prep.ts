/**
 * Display helpers for the assessment-prep screens. Nothing here scores or judges an answer:
 * Rails owns the keys and the scoring (`AssessmentPrep::*Scorer`). These only decide whether
 * an on-screen item has been answered, format clocks, and hold the scale labels, which must
 * match the positions Rails interprets (`AssessmentPrep::Responses`).
 */
import type { PrepItem } from "../api/schemas";

/** Rate items: position 1..4 on the effectiveness scale. */
export const RATE_SCALE = [
  "Very ineffective",
  "Somewhat ineffective",
  "Somewhat effective",
  "Very effective",
] as const;

/** Paired statements: position 1..4, 1 = strongly the left (A) statement. */
export const PAIR_SCALE = ["Strongly A", "Somewhat A", "Somewhat B", "Strongly B"] as const;

/** Single statements: 1..5. */
export const LIKERT_SCALE = [
  "Strongly disagree",
  "Disagree",
  "Neutral",
  "Agree",
  "Strongly agree",
] as const;

export type PrepResponses = Record<string, unknown>;

export interface MostLeast {
  most?: string;
  least?: string;
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

/** The ratings given so far on a rate item, keyed by option id. */
export function rateValue(value: unknown): Record<string, number> {
  if (!isRecord(value)) return {};
  const out: Record<string, number> = {};
  for (const [key, rating] of Object.entries(value)) {
    if (typeof rating === "number") out[key] = rating;
  }
  return out;
}

export function mostLeastValue(value: unknown): MostLeast {
  if (!isRecord(value)) return {};
  return {
    most: typeof value.most === "string" ? value.most : undefined,
    least: typeof value.least === "string" ? value.least : undefined,
  };
}

/** A rank item's current order: the saved order, or the order the options were shown in. */
export function rankValue(item: PrepItem, value: unknown): string[] {
  const ids = item.options.map((option) => option.id);
  if (Array.isArray(value) && value.length === ids.length && value.every((v) => ids.includes(v))) {
    return value as string[];
  }
  return ids;
}

/** Moves one entry of a rank order up (-1) or down (+1). */
export function moveRank(order: string[], index: number, delta: -1 | 1): string[] {
  const target = index + delta;
  if (target < 0 || target >= order.length) return order;
  const next = [...order];
  [next[index], next[target]] = [next[target] as string, next[index] as string];
  return next;
}

/**
 * Whether an item can be left. A rank item always has an order (the displayed one), so it
 * always counts as answered; the runner writes that order when the owner moves on.
 */
export function isAnswered(item: PrepItem, value: unknown): boolean {
  switch (item.type) {
    case "rate":
      return item.options.every((option) => rateValue(value)[option.id] !== undefined);
    case "mostleast": {
      const { most, least } = mostLeastValue(value);
      return most !== undefined && least !== undefined && most !== least;
    }
    case "choice":
      return typeof value === "string" && value !== "";
    case "rank":
      return true;
    case "pair":
    case "likert":
      return typeof value === "number";
    default:
      return false;
  }
}

/** Where to resume: the first unanswered item, or the last one when everything is answered. */
export function resumeIndex(items: PrepItem[], responses: PrepResponses): number {
  const first = items.findIndex(
    (item) => item.type !== "rank" && !isAnswered(item, responses[item.id]),
  );
  if (first >= 0) return first;
  const ranks = items.findIndex((item) => item.type === "rank" && responses[item.id] === undefined);
  return ranks >= 0 ? ranks : Math.max(items.length - 1, 0);
}

/** Seconds as m:ss (or h:mm:ss past an hour). Negative values clamp to 0:00. */
export function formatClock(totalSeconds: number): string {
  const s = Math.max(0, Math.floor(totalSeconds));
  const hours = Math.floor(s / 3600);
  const minutes = Math.floor((s % 3600) / 60);
  const seconds = String(s % 60).padStart(2, "0");
  return hours > 0
    ? `${hours}:${String(minutes).padStart(2, "0")}:${seconds}`
    : `${minutes}:${seconds}`;
}

/** Seconds from `nowMs` until an ISO deadline, or null when there is no deadline. */
export function secondsUntil(deadline: string | null, nowMs: number): number | null {
  if (deadline === null) return null;
  const at = Date.parse(deadline);
  return Number.isNaN(at) ? null : Math.round((at - nowMs) / 1000);
}

/** Seconds elapsed since an ISO timestamp. */
export function secondsSince(start: string, nowMs: number): number {
  const at = Date.parse(start);
  return Number.isNaN(at) ? 0 : Math.max(0, Math.round((nowMs - at) / 1000));
}

/** "12 Dec, 3:04 PM" in the device's locale: attempt history is about when *you* practised. */
export function formatAttemptDate(iso: string): string {
  const at = new Date(iso);
  if (Number.isNaN(at.getTime())) return "";
  return at.toLocaleString(undefined, {
    day: "numeric",
    month: "short",
    hour: "numeric",
    minute: "2-digit",
  });
}

export const KIND_TITLES: Record<string, string> = {
  work_simulation: "Work Simulation",
  work_style: "Work Style Surveys",
  repo_task: "AI-assisted repository task",
};

export const OUTCOME_LABELS: Record<string, string> = {
  correct: "Matched",
  partial: "Partial",
  missed: "Missed",
  unanswered: "Unanswered",
  flagged: "Flagged",
  unscored: "Unscored",
};

/** Review filter: items worth re-reading first. */
export function needsWork(outcome: string): boolean {
  return (
    outcome === "missed" ||
    outcome === "partial" ||
    outcome === "unanswered" ||
    outcome === "flagged"
  );
}

/**
 * Scenario text arrives hard-wrapped from YAML block scalars. Reflow it: blank lines separate
 * paragraphs, and single newlines inside a paragraph become spaces. Exhibits (logs, tables,
 * diffs) are not passed through this; they keep their exact layout.
 */
export function paragraphs(text: string): string[] {
  return text
    .split(/\n\s*\n/)
    .map((block) => block.replace(/\s*\n\s*/g, " ").trim())
    .filter((block) => block !== "");
}
