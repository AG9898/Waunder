/**
 * `/prep/problems`: the coding-practice checklist. The Blind 75 in NeetCode's category order
 * (config in Rails), each with a status the owner sets here, plus the problems the owner added
 * by hand ("My other problems"). Opening a problem goes to its notes and solution editor.
 * A status change is one PATCH, never retried by itself; a failure shows next to the select.
 */
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Link } from "react-router";

import { fetchPrepProblems, updatePrepProblem } from "../../api/endpoints";
import { apiErrorMessage } from "../../api/errors";
import { queryKeys } from "../../api/keys";
import type { PrepProblem, PrepProblems } from "../../api/schemas";
import {
  PROBLEM_DIFFICULTY_LABELS,
  PROBLEM_STATUSES,
  PROBLEM_STATUS_LABELS,
  solvedLabel,
  solvedPercent,
} from "../../lib/prep-problems";
import { AppChrome } from "../app-chrome";
import { LoadError, Loading } from "../load-state";
import { GithubSync } from "./github-sync";

export function PrepProblemsScreen() {
  const { data, error, isPending } = useQuery({
    queryKey: queryKeys.prep.problems(),
    queryFn: ({ signal }) => fetchPrepProblems({ signal }),
  });

  return (
    <div className="prep prep-problems">
      <AppChrome />
      <p className="prep-back">
        <Link to="/prep">← Assessment prep</Link>
      </p>
      <h1>Blind 75 checklist</h1>
      {data !== undefined ? (
        <ProblemsBody data={data} />
      ) : isPending ? (
        <Loading />
      ) : (
        <LoadError error={error} />
      )}
    </div>
  );
}

function ProblemsBody({ data }: { data: PrepProblems }) {
  const blind75 = data.summary.blind75;
  const solved = blind75.by_status.solved ?? 0;
  const percent = solvedPercent(solved, blind75.total);

  return (
    <>
      <section className="prep-progress" aria-label="Progress">
        <p className="prep-progress-headline">
          <strong>
            {solved}/{blind75.total}
          </strong>{" "}
          Blind 75 solved
        </p>
        <div
          className="prep-progress-bar"
          role="progressbar"
          aria-valuemin={0}
          aria-valuemax={100}
          aria-valuenow={percent}
          aria-label="Blind 75 solved"
        >
          <span style={{ width: `${percent}%` }} />
        </div>
        <ul className="prep-progress-counts">
          {PROBLEM_STATUSES.map((status) => (
            <li key={status} className={`prep-status-count prep-status-count--${status}`}>
              {PROBLEM_STATUS_LABELS[status]}: {data.summary.by_status[status] ?? 0}
            </li>
          ))}
        </ul>
        {data.custom.length > 0 ? (
          <p className="prep-progress-note">
            Counts include {data.custom.length} problem{data.custom.length === 1 ? "" : "s"} of your
            own.
          </p>
        ) : null}
      </section>
      <div className="prep-actions">
        <Link className="prep-start" to="/prep/problems/new">
          Add a problem
        </Link>
      </div>
      <GithubSync allowImport />
      {data.categories.map((category) => (
        <ProblemGroup key={category.name} name={category.name} problems={category.problems} />
      ))}
      <ProblemGroup name="My other problems" problems={data.custom} custom />
    </>
  );
}

function ProblemGroup({
  name,
  problems,
  custom = false,
}: {
  name: string;
  problems: PrepProblem[];
  custom?: boolean;
}) {
  return (
    <details className="prep-fold prep-problem-group" open={custom && problems.length > 0}>
      <summary className="prep-subhead">
        {name}
        <span className="prep-problem-group-count">{solvedLabel(problems)}</span>
      </summary>
      {problems.length === 0 ? (
        <p className="prep-problem-empty">
          Problems you add outside the Blind 75 show up here.{" "}
          <Link to="/prep/problems/new">Add a problem</Link>
        </p>
      ) : (
        <ul className="prep-problem-list">
          {problems.map((problem) => (
            <ProblemRow key={problem.slug} problem={problem} />
          ))}
        </ul>
      )}
    </details>
  );
}

function ProblemRow({ problem }: { problem: PrepProblem }) {
  return (
    <li className={`prep-problem prep-problem--${problem.status}`}>
      <div className="prep-problem-main">
        <Link className="prep-problem-title" to={`/prep/problems/${problem.slug}`}>
          {problem.title}
        </Link>
        {problem.difficulty !== "" ? (
          <span className={`repo-difficulty repo-difficulty--${problem.difficulty}`}>
            {PROBLEM_DIFFICULTY_LABELS[problem.difficulty] ?? problem.difficulty}
          </span>
        ) : null}
        {problem.notes !== "" || problem.solution !== "" ? (
          <span className="prep-problem-has-notes">notes</span>
        ) : null}
      </div>
      <div className="prep-problem-meta">
        <ProblemLinks problem={problem} />
        <StatusSelect problem={problem} />
      </div>
    </li>
  );
}

export function ProblemLinks({ problem }: { problem: PrepProblem }) {
  return (
    <span className="prep-problem-links">
      {problem.leetcode_url !== "" ? (
        <a href={problem.leetcode_url} target="_blank" rel="noreferrer">
          LeetCode
        </a>
      ) : null}
      {problem.neetcode_url !== "" ? (
        <a href={problem.neetcode_url} target="_blank" rel="noreferrer">
          NeetCode
        </a>
      ) : null}
      {problem.url !== "" ? (
        <a href={problem.url} target="_blank" rel="noreferrer">
          Link
        </a>
      ) : null}
    </span>
  );
}

function StatusSelect({ problem }: { problem: PrepProblem }) {
  const queryClient = useQueryClient();
  const save = useMutation({
    mutationFn: (status: string) => updatePrepProblem(problem.slug, { status }),
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: queryKeys.prep.problems() });
    },
  });
  // While the write and its refetch are in flight, show the choice just made.
  const value = save.isPending && save.variables !== undefined ? save.variables : problem.status;

  return (
    <span className="prep-problem-status">
      <select
        aria-label={`Status for ${problem.title}`}
        value={value}
        disabled={save.isPending}
        onChange={(event) => save.mutate(event.target.value)}
      >
        {PROBLEM_STATUSES.map((status) => (
          <option key={status} value={status}>
            {PROBLEM_STATUS_LABELS[status]}
          </option>
        ))}
      </select>
      {save.isError ? (
        <span className="prep-problem-status-error" role="alert">
          {apiErrorMessage(save.error) || "Not saved"}
        </span>
      ) : null}
    </span>
  );
}
