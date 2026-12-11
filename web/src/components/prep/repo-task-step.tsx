/**
 * The repository-task step on `/prep`: choose a scenario and, before starting, opt in to the
 * assistant mode (chat only, or allowed to edit files). Both choices are fixed for the attempt.
 */
import { useMutation, useQueryClient } from "@tanstack/react-query";
import { useState } from "react";
import { Link, useNavigate } from "react-router";

import { startRepoTask } from "../../api/endpoints";
import { apiErrorMessage } from "../../api/errors";
import { queryKeys } from "../../api/keys";
import type { PrepAttemptSummary, PrepOverview } from "../../api/schemas";
import { formatAttemptDate, formatClock } from "../../lib/prep";
import { DIFFICULTY_LABELS, MODE_LABELS } from "../../lib/repo-task";

export function RepoTaskStep({
  n,
  title,
  summary,
  config,
  attempts,
}: {
  n: number;
  title: string;
  summary: string;
  config: PrepOverview["repo_task"];
  attempts: PrepAttemptSummary[];
}) {
  const navigate = useNavigate();
  const queryClient = useQueryClient();
  const [scenario, setScenario] = useState("");
  const [mode, setMode] = useState("");
  const start = useMutation({
    mutationFn: () => startRepoTask(scenario, mode),
    onSuccess: async (attempt) => {
      queryClient.setQueryData(queryKeys.prep.attempt(attempt.id), attempt);
      await queryClient.invalidateQueries({ queryKey: queryKeys.prep.overview() });
      void navigate(`/prep/${attempt.id}`);
    },
  });
  const titles = Object.fromEntries(config.scenarios.map((s) => [s.slug, s.title]));
  const open = attempts.filter((a) => a.status !== "completed");
  const completed = attempts.filter((a) => a.status === "completed");
  const attemptedSlugs = new Set(completed.map((a) => a.scenario));

  return (
    <li className="prep-step">
      <h2 className="prep-step-title">
        <span className="prep-step-number">{n}</span>
        {title}
      </h2>
      <p className="prep-step-summary">{summary}</p>

      <fieldset className="repo-choice">
        <legend className="prep-subhead">Scenario</legend>
        <div className="repo-choice-grid">
          {config.scenarios.map((s) => (
            <label key={s.slug} className="repo-option">
              <input
                type="radio"
                name="repo-scenario"
                value={s.slug}
                checked={scenario === s.slug}
                onChange={() => setScenario(s.slug)}
              />
              <span className="repo-option-title">
                {s.title}
                <span className={`repo-difficulty repo-difficulty--${s.difficulty}`}>
                  {DIFFICULTY_LABELS[s.difficulty] ?? s.difficulty}
                </span>
                {attemptedSlugs.has(s.slug) ? <span className="repo-done">Tried</span> : null}
              </span>
              <span className="repo-option-summary">{s.summary}</span>
            </label>
          ))}
        </div>
      </fieldset>

      <fieldset className="repo-choice">
        <legend className="prep-subhead">Assistant</legend>
        <div className="repo-choice-grid repo-choice-grid--two">
          {config.assistant_modes.map((m) => (
            <label key={m.id} className="repo-option">
              <input
                type="radio"
                name="repo-mode"
                value={m.id}
                checked={mode === m.id}
                onChange={() => setMode(m.id)}
              />
              <span className="repo-option-title">{m.label}</span>
              <span className="repo-option-summary">{m.summary}</span>
            </label>
          ))}
        </div>
        <p className="prep-meta">
          Assistant: {config.assistant_model || "not configured"}. Written review:{" "}
          {config.review_model || "not configured"}. Python runs in your browser (the first run
          downloads it, about 10 MB).
        </p>
      </fieldset>

      <div className="prep-actions">
        <button
          className="prep-start"
          type="button"
          disabled={scenario === "" || mode === "" || start.isPending}
          onClick={() => start.mutate()}
        >
          {start.isPending ? "Starting…" : "Start the 60-minute task"}
        </button>
        {open.map((a) => (
          <Link key={a.id} className="prep-resume" to={`/prep/${a.id}`}>
            {a.status === "grading" ? "Finish grading" : "Resume"}:{" "}
            {titles[a.scenario] ?? a.scenario} ({MODE_LABELS[a.assistant_mode] ?? a.assistant_mode})
          </Link>
        ))}
      </div>
      {start.isError ? (
        <p className="prep-error" role="alert">
          {apiErrorMessage(start.error) || "Could not start the task. Please try again."}
        </p>
      ) : null}

      {completed.length > 0 ? (
        <table className="prep-history">
          <thead>
            <tr>
              <th scope="col">Taken</th>
              <th scope="col">Scenario</th>
              <th scope="col">Assistant</th>
              <th scope="col">Score</th>
              <th scope="col">Verdict</th>
              <th scope="col">Time</th>
            </tr>
          </thead>
          <tbody>
            {completed.map((a) => (
              <tr key={a.id}>
                <td>
                  <Link to={`/prep/${a.id}`}>{formatAttemptDate(a.completed_at)}</Link>
                </td>
                <td>{titles[a.scenario] ?? a.scenario}</td>
                <td>{a.assistant_mode === "edit" ? "Edits" : "Chat"}</td>
                <td>{a.score === null ? "–" : `${a.score}%`}</td>
                <td>
                  <span className={`prep-band prep-band--${a.band}`}>{a.verdict}</span>
                </td>
                <td>{a.duration_seconds === null ? "–" : formatClock(a.duration_seconds)}</td>
              </tr>
            ))}
          </tbody>
        </table>
      ) : null}
    </li>
  );
}
