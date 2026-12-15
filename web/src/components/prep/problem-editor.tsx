/**
 * `/prep/problems/:slug`: one checklist problem's status, Markdown notes and Python solution.
 * Edits autosave to Rails after a pause (`PROBLEM_AUTOSAVE_MS`). A failed save is shown with a
 * manual Save button and is never retried by itself (project rule); a pending save is sent when
 * the owner leaves the screen. A problem the owner added also has its own title, link,
 * difficulty and category, and can be deleted. CodeMirror loads lazily with this screen.
 */
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Suspense, lazy, useEffect, useRef, useState } from "react";
import { Link, useNavigate, useParams } from "react-router";

import { deletePrepProblem, fetchPrepProblems, updatePrepProblem } from "../../api/endpoints";
import { apiErrorMessage } from "../../api/errors";
import { queryKeys } from "../../api/keys";
import type { PrepProblem, PrepProblemEdit } from "../../api/schemas";
import {
  PROBLEM_AUTOSAVE_MS,
  PROBLEM_DIFFICULTY_LABELS,
  findProblem,
} from "../../lib/prep-problems";
import { needsTidy, tidyPython } from "../../lib/python-format";
import { AppChrome } from "../app-chrome";
import { LoadError, Loading } from "../load-state";
import { GithubSync } from "./github-sync";
import { SolutionAnalysis } from "./solution-analysis";
import { CustomFields, NotesField, StatusField, type ProblemFields } from "./problem-fields";
import { ProblemLinks } from "./problems";

const CodeEditor = lazy(() =>
  import("./code-editor").then((module) => ({ default: module.CodeEditor })),
);
// Pyodide and its worker are only pulled in when a problem screen is open, never on the
// checklist, and the worker itself only loads Python on the first Run.
const SolutionRunner = lazy(() =>
  import("./solution-runner").then((module) => ({ default: module.SolutionRunner })),
);

type SaveState = "saved" | "unsaved" | "saving" | "error";

export function PrepProblemScreen() {
  const slug = useParams().slug ?? "";
  const { data, error, isPending } = useQuery({
    queryKey: queryKeys.prep.problems(),
    queryFn: ({ signal }) => fetchPrepProblems({ signal }),
  });
  const problem = data === undefined ? undefined : findProblem(data, slug);

  return (
    <div className="prep prep-problem-page">
      <AppChrome />
      <p className="prep-back">
        <Link to="/prep/problems">← Blind 75 checklist</Link>
      </p>
      {problem !== undefined ? (
        <ProblemEditor key={problem.slug} problem={problem} />
      ) : data !== undefined ? (
        <>
          <h1>Problem not found</h1>
          <p className="prep-problem-empty">
            There is no checklist problem called “{slug}”.{" "}
            <Link to="/prep/problems">Back to the checklist</Link>
          </p>
        </>
      ) : isPending ? (
        <Loading />
      ) : (
        <LoadError error={error} />
      )}
    </div>
  );
}

function fieldsOf(problem: PrepProblem): ProblemFields {
  return {
    status: problem.status,
    notes: problem.notes,
    solution: problem.solution,
    title: problem.title,
    url: problem.url,
    difficulty: problem.difficulty,
    category: problem.category,
  };
}

function editOf(fields: ProblemFields, custom: boolean): PrepProblemEdit {
  const { status, notes, solution, title, url, difficulty, category } = fields;
  return custom
    ? { status, notes, solution, title, url, difficulty, category }
    : { status, notes, solution };
}

function ProblemEditor({ problem }: { problem: PrepProblem }) {
  const queryClient = useQueryClient();
  const navigate = useNavigate();
  const custom = problem.source === "custom";
  // Seeded once: a background refetch of the list must not overwrite what is being typed.
  const [fields, setFields] = useState(() => fieldsOf(problem));
  const [saveState, setSaveState] = useState<SaveState>("saved");
  const [saveError, setSaveError] = useState("");
  const [armed, setArmed] = useState(false);
  const latest = useRef(fields);
  const dirty = useRef(false);
  const inFlight = useRef(false);
  const saveRef = useRef<() => void>(() => undefined);

  const remove = useMutation({
    mutationFn: () => deletePrepProblem(problem.slug),
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: queryKeys.prep.problems() });
      void navigate("/prep/problems", { replace: true });
    },
  });

  // One write at a time. Edits made while a save is in flight go out after it succeeds
  // (that is new content, not a retry); after a failure nothing is sent until the owner
  // edits again or presses Save.
  function saveNow() {
    if (inFlight.current) return;
    inFlight.current = true;
    dirty.current = false;
    setSaveState("saving");
    updatePrepProblem(problem.slug, editOf(latest.current, custom)).then(
      () => {
        inFlight.current = false;
        void queryClient.invalidateQueries({ queryKey: queryKeys.prep.problems() });
        if (dirty.current) {
          saveRef.current();
        } else {
          setSaveState("saved");
        }
      },
      (error: unknown) => {
        inFlight.current = false;
        setSaveError(apiErrorMessage(error));
        setSaveState("error");
      },
    );
  }

  useEffect(() => {
    saveRef.current = saveNow;
  });

  useEffect(() => {
    latest.current = fields;
    if (!dirty.current) return;
    const timer = window.setTimeout(() => saveRef.current(), PROBLEM_AUTOSAVE_MS);
    return () => window.clearTimeout(timer);
  }, [fields]);

  // Leaving with an edit still waiting for its pause: send it now rather than drop it.
  useEffect(
    () => () => {
      if (dirty.current && !inFlight.current) saveRef.current();
    },
    [],
  );

  function update(patch: Partial<ProblemFields>) {
    dirty.current = true;
    setSaveState("unsaved");
    setFields((current) => ({ ...current, ...patch }));
  }

  return (
    <>
      <h1>{custom ? fields.title || "Untitled problem" : problem.title}</h1>
      <div className="prep-problem-head">
        {(custom ? fields.difficulty : problem.difficulty) !== "" ? (
          <span
            className={`repo-difficulty repo-difficulty--${custom ? fields.difficulty : problem.difficulty}`}
          >
            {PROBLEM_DIFFICULTY_LABELS[custom ? fields.difficulty : problem.difficulty] ??
              problem.difficulty}
          </span>
        ) : null}
        {problem.category !== "" && !custom ? (
          <span className="prep-problem-category">{problem.category}</span>
        ) : null}
        <ProblemLinks problem={custom ? { ...problem, url: fields.url } : problem} />
        <span className={`repo-save repo-save--${saveState}`} aria-live="polite">
          {saveState === "saved"
            ? "Saved"
            : saveState === "saving"
              ? "Saving…"
              : saveState === "unsaved"
                ? "Unsaved"
                : "Not saved"}
        </span>
        {saveState === "error" ? (
          <button className="prep-problem-save" type="button" onClick={() => saveNow()}>
            Save
          </button>
        ) : null}
      </div>
      {saveState === "error" ? (
        <p className="prep-error" role="alert">
          {saveError || "Could not save. Your edits are still here; press Save to try again."}
        </p>
      ) : null}
      <StatusField value={fields.status} onChange={(status) => update({ status })} />
      {custom ? <CustomFields fields={fields} onChange={update} /> : null}
      <NotesField value={fields.notes} onChange={(notes) => update({ notes })} />
      <section className="prep-problem-code">
        <div className="prep-problem-notes-head">
          <h2 className="prep-subhead">Solution (Python)</h2>
          <button
            type="button"
            disabled={!needsTidy(fields.solution)}
            title="Tabs to spaces, trailing whitespace and stray blank lines. Nothing is rewritten."
            onClick={() => update({ solution: tidyPython(latest.current.solution) })}
          >
            Tidy
          </button>
        </div>
        <Suspense fallback={<Loading />}>
          <CodeEditor
            path={`${problem.slug}.py`}
            value={fields.solution}
            onChange={(solution) => {
              if (solution !== latest.current.solution) update({ solution });
            }}
          />
        </Suspense>
      </section>
      <Suspense fallback={<Loading />}>
        <SolutionRunner
          slug={problem.slug}
          solution={fields.solution}
          checks={problem.checks}
        />
      </Suspense>
      <SolutionAnalysis
        slug={problem.slug}
        analysis={problem.analysis}
        hasSolution={fields.solution.trim() !== ""}
      />
      <GithubSync
        slug={problem.slug}
        blockedReason={
          saveState === "saved"
            ? ""
            : "GitHub gets the saved copy, so this waits until your edit has been saved."
        }
      />
      {custom ? (
        <div className="prep-actions prep-problem-delete">
          {armed ? (
            <>
              <button
                className="prep-problem-delete-confirm"
                type="button"
                disabled={remove.isPending}
                onClick={() => remove.mutate()}
              >
                {remove.isPending ? "Deleting…" : "Delete for good"}
              </button>
              <button type="button" onClick={() => setArmed(false)}>
                Keep it
              </button>
            </>
          ) : (
            <button type="button" onClick={() => setArmed(true)}>
              Delete this problem
            </button>
          )}
          {remove.isError ? (
            <p className="prep-error" role="alert">
              {apiErrorMessage(remove.error) || "Could not delete the problem."}
            </p>
          ) : null}
        </div>
      ) : null}
    </>
  );
}
