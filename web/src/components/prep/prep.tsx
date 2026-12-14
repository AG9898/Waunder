/**
 * `/prep`: the assessment-prep page. Step 1 links out to coding practice; the next steps start
 * scored practice runs of the work simulation, the work-style surveys and the AI-assisted
 * repository task, whose banks, keys and scoring all live in Rails (`AssessmentPrep::*`). The attempt history is
 * stored server-side so progress (and a later agent review) survives across devices and days.
 */
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Link, useNavigate } from "react-router";

import { fetchPrep, startPrepAttempt } from "../../api/endpoints";
import { apiErrorMessage } from "../../api/errors";
import { queryKeys } from "../../api/keys";
import type { PrepAttemptSummary, PrepOverview } from "../../api/schemas";
import { formatAttemptDate, formatClock } from "../../lib/prep";
import { AppChrome } from "../app-chrome";
import { LoadError, Loading } from "../load-state";
import { RepoTaskStep } from "./repo-task-step";

export function PrepScreen() {
  const { data, error, isPending } = useQuery({
    queryKey: queryKeys.prep.overview(),
    queryFn: ({ signal }) => fetchPrep({ signal }),
  });

  return (
    <div className="prep">
      <AppChrome />
      <h1>Assessment prep</h1>
      <p className="prep-lede">
        Amazon SDE online assessment, step by step. Everything is scored strictly, and keys and
        explanations appear only after you submit.
      </p>
      {data !== undefined ? (
        <PrepBody overview={data} />
      ) : isPending ? (
        <Loading />
      ) : (
        <LoadError error={error} />
      )}
    </div>
  );
}

function PrepBody({ overview }: { overview: PrepOverview }) {
  const { coding } = overview;
  return (
    <ol className="prep-steps">
      <li className="prep-step">
        <StepHeading n={1} title={coding.title} />
        <p className="prep-step-summary">{coding.summary}</p>
        <h3 className="prep-subhead">Plan</h3>
        <ol className="prep-plan">
          {coding.plan.map((line) => (
            <li key={line}>{line}</li>
          ))}
        </ol>
        <div className="prep-actions prep-checklist-link">
          <Link className="prep-start" to="/prep/problems">
            Blind 75 checklist
          </Link>
          <span className="prep-best">Track status, notes and your solution per problem.</span>
        </div>
        <details className="prep-fold">
          <summary className="prep-subhead">Patterns to know ({coding.topics.length})</summary>
          <ul className="prep-topics">
            {coding.topics.map((topic) => (
              <li key={topic.name} className="prep-topic">
                <span className={`prep-priority prep-priority--${topic.priority}`}>
                  {topic.priority}
                </span>
                <span className="prep-topic-name">{topic.name}</span>
                <span className="prep-topic-note">{topic.note}</span>
              </li>
            ))}
          </ul>
        </details>
        <h3 className="prep-subhead">Where to practise</h3>
        <ul className="prep-resources">
          {coding.resources.map((resource) => (
            <li key={resource.url} className="prep-resource">
              <a href={resource.url} target="_blank" rel="noreferrer">
                {resource.title}
              </a>
              <span className="prep-resource-kind">{resource.kind}</span>
              <p>{resource.why}</p>
            </li>
          ))}
        </ul>
      </li>
      {overview.sections.map((section, index) =>
        section.kind === "repo_task" ? (
          <RepoTaskStep
            key={section.kind}
            n={index + 2}
            title={section.title}
            summary={section.summary}
            config={overview.repo_task}
            attempts={overview.attempts.filter((attempt) => attempt.kind === section.kind)}
          />
        ) : (
          <PracticeStep
            key={section.kind}
            n={index + 2}
            kind={section.kind}
            title={section.title}
            summary={section.summary}
            attempts={overview.attempts.filter((attempt) => attempt.kind === section.kind)}
          />
        ),
      )}
    </ol>
  );
}

function StepHeading({ n, title }: { n: number; title: string }) {
  return (
    <h2 className="prep-step-title">
      <span className="prep-step-number">{n}</span>
      {title}
    </h2>
  );
}

function PracticeStep({
  n,
  kind,
  title,
  summary,
  attempts,
}: {
  n: number;
  kind: string;
  title: string;
  summary: string;
  attempts: PrepAttemptSummary[];
}) {
  const navigate = useNavigate();
  const queryClient = useQueryClient();
  const start = useMutation({
    mutationFn: () => startPrepAttempt(kind),
    onSuccess: async (attempt) => {
      queryClient.setQueryData(queryKeys.prep.attempt(attempt.id), attempt);
      await queryClient.invalidateQueries({ queryKey: queryKeys.prep.overview() });
      void navigate(`/prep/${attempt.id}`);
    },
  });
  const inProgress = attempts.find((attempt) => attempt.status === "in_progress");
  const completed = attempts.filter((attempt) => attempt.status === "completed");
  const best = completed.reduce<number | null>(
    (max, attempt) =>
      attempt.score !== null && (max === null || attempt.score > max) ? attempt.score : max,
    null,
  );

  return (
    <li className="prep-step">
      <StepHeading n={n} title={title} />
      <p className="prep-step-summary">{summary}</p>
      <div className="prep-actions">
        <button
          className="prep-start"
          type="button"
          disabled={start.isPending}
          onClick={() => start.mutate()}
        >
          {start.isPending ? "Starting…" : completed.length > 0 ? "Start a new attempt" : "Start"}
        </button>
        {inProgress ? (
          <Link className="prep-resume" to={`/prep/${inProgress.id}`}>
            Resume attempt ({inProgress.answered_count}/{inProgress.item_count} answered)
          </Link>
        ) : null}
        {best !== null ? <span className="prep-best">Best: {best}%</span> : null}
      </div>
      {start.isError ? (
        <p className="prep-error" role="alert">
          {apiErrorMessage(start.error) || "Could not start the attempt. Please try again."}
        </p>
      ) : null}
      {completed.length > 0 ? (
        <table className="prep-history">
          <thead>
            <tr>
              <th scope="col">Taken</th>
              <th scope="col">Score</th>
              <th scope="col">Verdict</th>
              <th scope="col">Time</th>
            </tr>
          </thead>
          <tbody>
            {completed.map((attempt) => (
              <tr key={attempt.id}>
                <td>
                  <Link to={`/prep/${attempt.id}`}>{formatAttemptDate(attempt.completed_at)}</Link>
                </td>
                <td>{attempt.score === null ? "–" : `${attempt.score}%`}</td>
                <td>
                  <span className={`prep-band prep-band--${attempt.band}`}>{attempt.verdict}</span>
                </td>
                <td>
                  {attempt.duration_seconds === null ? "–" : formatClock(attempt.duration_seconds)}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      ) : null}
    </li>
  );
}
