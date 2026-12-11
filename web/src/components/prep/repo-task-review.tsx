/**
 * The graded repository task: the deterministic score from the hidden tests, each reported
 * behaviour with its root cause and fix notes, the owner's diff next to the reference fix, the
 * assistant transcript, and the written review (which arrives a little later, from Rails' job).
 */
import { useState } from "react";

import type { PrepAttempt, RepoTaskChange, RepoTaskResult } from "../../api/schemas";
import { formatClock, paragraphs } from "../../lib/prep";
import { MODE_LABELS, diffLineKind } from "../../lib/repo-task";
import { PrepAgentPanel } from "./prep-agent-panel";
import { RichText } from "./rich-text";

export function RepoTaskReview({
  attempt,
  result,
}: {
  attempt: PrepAttempt;
  result: RepoTaskResult;
}) {
  const review = result.review;
  const assessments = Object.fromEntries(review.behaviours.map((b) => [b.id, b.assessment]));

  return (
    <div className="prep-review repo-review">
      <section className={`prep-scorecard prep-scorecard--${result.verdict.band}`}>
        <p className="prep-score">{result.score}%</p>
        <div>
          <p className="prep-verdict">{result.verdict.label}</p>
          <p className="prep-verdict-summary">{result.verdict.summary}</p>
          <p className="prep-meta">
            {result.scenario.title} · {MODE_LABELS[result.assistant_mode] ?? result.assistant_mode}{" "}
            · solved {result.solved}/{result.total} · regressions intact {result.regressions.passed}
            /{result.regressions.total} · visible tests {result.visible.passed}/
            {result.visible.total} · {result.test_runs} test runs · {result.assistant_messages}{" "}
            assistant messages
            {attempt.duration_seconds !== null ? ` · ${formatClock(attempt.duration_seconds)}` : ""}
          </p>
        </div>
      </section>

      {result.red_flags.length > 0 ? (
        <section className="prep-panel prep-flags">
          <h2>Red flags</h2>
          <ul>
            {result.red_flags.map((flag) => (
              <li key={flag.message}>{flag.message}</li>
            ))}
          </ul>
        </section>
      ) : null}

      <section className="prep-panel repo-written">
        <h2>Review</h2>
        {review.status === "ready" ? (
          <>
            {paragraphs(review.summary).map((p) => (
              <p key={p}>{p}</p>
            ))}
            <h3 className="prep-subhead">How you worked</h3>
            <p>{review.process}</p>
            <h3 className="prep-subhead">
              Using the assistant{" "}
              <span className="repo-rating">{review.ai_collaboration.rating}/5</span>
            </h3>
            <ul className="repo-bullets">
              {review.ai_collaboration.went_well.map((t) => (
                <li key={`w-${t}`} className="repo-good">
                  {t}
                </li>
              ))}
              {review.ai_collaboration.improve.map((t) => (
                <li key={`i-${t}`} className="repo-improve">
                  {t}
                </li>
              ))}
            </ul>
            <h3 className="prep-subhead">The code</h3>
            <p>{review.code_quality}</p>
            <h3 className="prep-subhead">Next time</h3>
            <ul className="repo-bullets">
              {review.next_time.map((t) => (
                <li key={t}>{t}</li>
              ))}
            </ul>
            <p className="prep-meta">Written by {review.model}.</p>
          </>
        ) : review.status === "pending" ? (
          <p className="prep-meta">
            Writing the review of your fix and your assistant use… (about a minute)
          </p>
        ) : (
          <p className="prep-meta">
            No written review: {review.error || review.status}. The score above stands.
          </p>
        )}
      </section>

      <section className="prep-panel">
        <h2>Reported issues</h2>
        <div className="repo-behaviours">
          {result.behaviours.map((b) => (
            <details key={b.id} className="prep-review-item" open={!b.solved}>
              <summary>
                <span
                  className={`prep-outcome prep-outcome--${b.solved ? "correct" : b.passed > 0 ? "partial" : "missed"}`}
                >
                  {b.passed}/{b.total}
                </span>
                <span className="prep-review-title">
                  {b.title} <span className="prep-meta">({b.kind})</span>
                </span>
              </summary>
              <dl className="repo-facts">
                <dt>Reported</dt>
                <dd>{b.symptom}</dd>
                <dt>Root cause</dt>
                <dd>{b.root_cause}</dd>
                <dt>What a good fix does</dt>
                <dd>{b.fix_notes}</dd>
                {assessments[b.id] ? (
                  <>
                    <dt>Your fix</dt>
                    <dd>{assessments[b.id]}</dd>
                  </>
                ) : null}
              </dl>
              {b.tests.some((t) => t.outcome !== "passed") ? (
                <ul className="repo-test-list">
                  {b.tests
                    .filter((t) => t.outcome !== "passed")
                    .map((t) => (
                      <li key={t.name} className="repo-test repo-test--failed">
                        <span className="repo-test-outcome">✗</span>
                        <span className="repo-test-name">{t.name}</span>
                        {t.message ? (
                          <pre className="repo-code repo-test-message">{t.message}</pre>
                        ) : null}
                      </li>
                    ))}
                </ul>
              ) : null}
            </details>
          ))}
          {result.regressions.broken.length > 0 ? (
            <details className="prep-review-item" open>
              <summary>
                <span className="prep-outcome prep-outcome--missed">Broken</span>
                <span className="prep-review-title">Existing behaviour your change broke</span>
              </summary>
              <ul className="repo-test-list">
                {result.regressions.broken.map((t) => (
                  <li key={t.name} className="repo-test repo-test--failed">
                    <span className="repo-test-outcome">✗</span>
                    <span className="repo-test-name">{t.name}</span>
                    {t.message ? (
                      <pre className="repo-code repo-test-message">{t.message}</pre>
                    ) : null}
                  </li>
                ))}
              </ul>
            </details>
          ) : null}
        </div>
      </section>

      <ChangesPanel yours={result.your_changes} reference={result.reference_changes} />

      {attempt.transcript.length > 0 ? (
        <section className="prep-panel">
          <details>
            <summary className="repo-summary-heading">
              Assistant transcript ({attempt.transcript.length / 2} exchanges)
            </summary>
            <ol className="repo-chat-log">
              {attempt.transcript.map((entry, index) => (
                <li key={index} className={`repo-msg repo-msg--${entry.role}`}>
                  <RichText text={entry.text} />
                  {entry.edits.length > 0 ? (
                    <span className="repo-msg-meta">Edited {entry.edits.join(", ")}</span>
                  ) : null}
                </li>
              ))}
            </ol>
          </details>
        </section>
      ) : null}

      <details className="prep-panel">
        <summary className="repo-summary-heading">The task as it was given</summary>
        <RichText text={result.scenario.prompt} />
      </details>

      <PrepAgentPanel attemptId={attempt.id} version={review.status} />
    </div>
  );
}

function ChangesPanel({
  yours,
  reference,
}: {
  yours: RepoTaskChange[];
  reference: RepoTaskChange[];
}) {
  const [view, setView] = useState<"yours" | "reference">("yours");
  const changes = view === "yours" ? yours : reference;
  return (
    <section className="prep-panel">
      <div className="prep-items-head">
        <h2>Changes</h2>
        <div className="prep-filter" role="group" aria-label="Which changes">
          <button type="button" aria-pressed={view === "yours"} onClick={() => setView("yours")}>
            Yours ({yours.length})
          </button>
          <button
            type="button"
            aria-pressed={view === "reference"}
            onClick={() => setView("reference")}
          >
            Reference fix ({reference.length})
          </button>
        </div>
      </div>
      {changes.length === 0 ? <p className="prep-meta">No files changed.</p> : null}
      {changes.map((change) => (
        <details key={change.path} className="repo-diff-file" open>
          <summary>
            <code>{change.path}</code>{" "}
            <span className="prep-meta">
              {change.status} · +{change.added} −{change.removed}
            </span>
          </summary>
          <pre className="repo-diff">
            {change.diff.split("\n").map((line, index) => (
              <span key={index} className={`repo-diff-line repo-diff-line--${diffLineKind(line)}`}>
                {line}
                {"\n"}
              </span>
            ))}
          </pre>
        </details>
      ))}
    </section>
  );
}
