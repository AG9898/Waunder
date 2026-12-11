/**
 * The review of a submitted attempt, rendered from Rails' frozen `result`: score and verdict,
 * red flags, what to improve, principle and type/section breakdowns, then every item with the
 * owner's answer next to the key and the reasoning. The same result is available as Markdown
 * (GET /api/prep/attempts/:id/report, or `bin/prep-report`) for an agent to go over later.
 */
import { useQuery } from "@tanstack/react-query";
import { useState } from "react";

import { fetchPrepReport } from "../../api/endpoints";
import { queryKeys } from "../../api/keys";
import type { PrepAttempt, PrepResult, PrepReviewItem } from "../../api/schemas";
import { OUTCOME_LABELS, formatClock, needsWork, paragraphs } from "../../lib/prep";
import { CopyButton } from "../copy-button";

export function PrepReview({ attempt, result }: { attempt: PrepAttempt; result: PrepResult }) {
  const [filter, setFilter] = useState<"work" | "all">("work");
  const report = useQuery({
    queryKey: [...queryKeys.prep.attempt(attempt.id), "report"],
    queryFn: ({ signal }) => fetchPrepReport(attempt.id, { signal }),
    staleTime: Infinity,
  });
  const items =
    filter === "all" ? result.items : result.items.filter((item) => needsWork(item.outcome));
  const breakdown = result.by_type.length > 0 ? result.by_type : result.by_section;

  return (
    <div className="prep-review">
      <section className={`prep-scorecard prep-scorecard--${result.verdict.band}`}>
        <p className="prep-score">{result.score}%</p>
        <div>
          <p className="prep-verdict">{result.verdict.label}</p>
          <p className="prep-verdict-summary">{result.verdict.summary}</p>
          <p className="prep-meta">
            {result.answered}/{result.total} answered
            {attempt.duration_seconds !== null ? ` · ${formatClock(attempt.duration_seconds)}` : ""}
            {result.overtime ? " · past the time limit" : ""}
          </p>
        </div>
      </section>

      {result.red_flags.length > 0 ? (
        <section className="prep-panel prep-flags">
          <h2>Red flags</h2>
          <ul>
            {result.red_flags.map((flag, index) => (
              <li key={`${flag.item_id ?? "all"}-${index}`}>{flag.message}</li>
            ))}
          </ul>
        </section>
      ) : null}

      <section className="prep-panel">
        <h2>What to improve</h2>
        <ul className="prep-improvements">
          {result.improvements.map((tip) => (
            <li key={tip}>{tip}</li>
          ))}
        </ul>
      </section>

      <section className="prep-panel">
        <h2>By principle</h2>
        <ScoreBars rows={result.by_principle} />
        <h2 className="prep-panel-second">
          {result.by_type.length > 0 ? "By item type" : "By survey"}
        </h2>
        <ScoreBars rows={breakdown} />
      </section>

      <section className="prep-panel">
        <div className="prep-items-head">
          <h2>Item review</h2>
          <div className="prep-filter" role="group" aria-label="Which items">
            <button
              type="button"
              aria-pressed={filter === "work"}
              onClick={() => setFilter("work")}
            >
              Needs work ({result.items.filter((item) => needsWork(item.outcome)).length})
            </button>
            <button type="button" aria-pressed={filter === "all"} onClick={() => setFilter("all")}>
              All ({result.items.length})
            </button>
          </div>
        </div>
        {items.length === 0 ? (
          <p className="prep-empty">Nothing to fix here. Every item matched.</p>
        ) : null}
        <div className="prep-review-items">
          {items.map((item) =>
            result.kind === "work_simulation" ? (
              <SimulationReview key={item.id} item={item} />
            ) : (
              <StyleReview key={item.id} item={item} />
            ),
          )}
        </div>
      </section>

      <section className="prep-panel prep-agent">
        <h2>Review with an agent</h2>
        <p>
          Copy the full review as Markdown to paste into a session, or ask an agent to run{" "}
          <code>bin/prep-report {attempt.id}</code> against the api service. Every attempt is
          stored.
        </p>
        {report.data !== undefined ? (
          <CopyButton text={report.data} label="Copy review as Markdown" />
        ) : (
          <p className="prep-meta">
            {report.isError ? "Could not load the report." : "Preparing report…"}
          </p>
        )}
      </section>
    </div>
  );
}

function ScoreBars({ rows }: { rows: PrepResult["by_principle"] }) {
  return (
    <ul className="prep-bars">
      {rows.map((row) => (
        <li key={row.key} className="prep-bar-row">
          <span className="prep-bar-name">
            {row.name} <span className="prep-meta">({row.items})</span>
          </span>
          <span className="prep-bar" aria-hidden="true">
            <span className={barClass(row.score)} style={{ width: `${Math.max(row.score, 2)}%` }} />
          </span>
          <span className="prep-bar-score">{Math.round(row.score)}%</span>
        </li>
      ))}
    </ul>
  );
}

function barClass(score: number): string {
  if (score >= 80) return "is-high";
  if (score >= 60) return "is-mid";
  return "is-low";
}

function OutcomeChip({ outcome }: { outcome: string }) {
  return (
    <span className={`prep-outcome prep-outcome--${outcome}`}>
      {OUTCOME_LABELS[outcome] ?? outcome}
    </span>
  );
}

function SimulationReview({ item }: { item: PrepReviewItem }) {
  return (
    <details className="prep-review-item">
      <summary>
        <OutcomeChip outcome={item.outcome} />
        <span className="prep-review-title">{item.subject}</span>
        <span className="prep-meta">
          {item.type_name} · {Math.round(item.score * 100)}%
        </span>
      </summary>
      <div className="prep-review-body">
        <p className="prep-meta">
          {item.from} · {item.principles.join(", ")}
        </p>
        {paragraphs(item.context).map((block) => (
          <p key={block} className="prep-context">
            {block}
          </p>
        ))}
        {item.exhibit ? <pre className="prep-exhibit">{item.exhibit}</pre> : null}
        <p className="prep-prompt">{item.prompt}</p>
        <ul className="prep-review-options">
          {item.options.map((option) => (
            <li key={option.id}>
              <p className="prep-option-text">{option.text}</p>
              <p className="prep-review-compare">
                <span className="prep-key">Key: {option.key_label}</span>
                <span className="prep-yours">You: {option.your ?? "–"}</span>
              </p>
              <p className="prep-rationale">{option.rationale}</p>
            </li>
          ))}
        </ul>
        {item.flags.length > 0 ? <p className="prep-flag-line">{item.flags.join(" ")}</p> : null}
        <p className="prep-why">
          <strong>Why:</strong> {item.explanation}
        </p>
        <p className="prep-next-time">
          <strong>Next time:</strong> {item.takeaway}
        </p>
      </div>
    </details>
  );
}

function StyleReview({ item }: { item: PrepReviewItem }) {
  const title = item.text || `${item.statements?.A ?? ""} / ${item.statements?.B ?? ""}`;
  return (
    <details className="prep-review-item">
      <summary>
        <OutcomeChip outcome={item.outcome} />
        <span className="prep-review-title">{title}</span>
        {item.outcome !== "unscored" ? (
          <span className="prep-meta">{Math.round(item.alignment * 100)}%</span>
        ) : null}
      </summary>
      <div className="prep-review-body">
        {item.statements ? (
          <div className="prep-pair">
            <p className="prep-statement">
              <span className="prep-statement-tag">A</span>
              {item.statements.A}
            </p>
            <p className="prep-statement">
              <span className="prep-statement-tag">B</span>
              {item.statements.B}
            </p>
          </div>
        ) : (
          <p className="prep-statement">{item.text}</p>
        )}
        <p className="prep-review-compare">
          <span className="prep-yours">You: {item.your_label ?? "–"}</span>
          <span className="prep-key">Aligned: {item.aligned_label}</span>
        </p>
        <p className="prep-meta">
          {item.principles.join(", ")}
          {item.impression ? " · faking-good check" : ""}
          {item.consistency_group ? " · consistency-checked" : ""}
        </p>
        <p className="prep-why">
          <strong>Why:</strong> {item.note}
        </p>
        <p className="prep-next-time">
          <strong>Next time:</strong> {item.takeaway}
        </p>
      </div>
    </details>
  );
}
