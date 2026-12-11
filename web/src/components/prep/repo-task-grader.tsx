/**
 * A submitted repository task waiting to be graded: runs the visible and hidden suites on the
 * frozen files in the browser and reports the outcomes to Rails, which scores them. Reopening a
 * `grading` attempt (closed tab, lost connection) lands here again and resumes.
 */
import { useMutation, useQueryClient } from "@tanstack/react-query";
import { useEffect, useRef, useState } from "react";

import { gradeRepoTask } from "../../api/endpoints";
import { apiErrorMessage } from "../../api/errors";
import { queryKeys } from "../../api/keys";
import type { PrepAttempt } from "../../api/schemas";
import { usePythonRunner } from "../../lib/pyodide/runner-context";
import type { TestOutcome } from "../../lib/pyodide/runner";
import { gradingFailure } from "../../lib/repo-task";

export function RepoTaskGrader({ attempt }: { attempt: PrepAttempt }) {
  const queryClient = useQueryClient();
  const runner = usePythonRunner();
  const [phase, setPhase] = useState<"running" | "load-failed" | "posting">("running");
  const [loadError, setLoadError] = useState("");
  const started = useRef(false);

  const grade = useMutation({
    mutationFn: (results: { visible: TestOutcome[]; hidden: TestOutcome[] }) =>
      gradeRepoTask(attempt.id, results),
    onSuccess: async (next) => {
      queryClient.setQueryData(queryKeys.prep.attempt(attempt.id), next);
      await queryClient.invalidateQueries({ queryKey: queryKeys.prep.overview() });
    },
  });
  const gradeRef = useRef(grade.mutate);

  useEffect(() => {
    gradeRef.current = grade.mutate;
  });

  async function runSuites() {
    setPhase("running");
    let visible: TestOutcome[] = [];
    let hidden: TestOutcome[];
    try {
      visible = (await runner.run(attempt.files, "visible")).tests;
      hidden = (await runner.run(attempt.files, "hidden", attempt.hidden_tests)).tests;
    } catch (error) {
      const failure = gradingFailure(error);
      if (!failure.gradable) {
        setLoadError(failure.outcome[0]?.message ?? "");
        setPhase("load-failed");
        return;
      }
      hidden = failure.outcome;
    }
    setPhase("posting");
    gradeRef.current({ visible, hidden });
  }

  const runRef = useRef(runSuites);
  useEffect(() => {
    runRef.current = runSuites;
  });

  useEffect(() => {
    // Once per mount, including React's development double-invoke.
    if (started.current) return;
    started.current = true;
    void runRef.current();
  }, []);

  return (
    <section className="prep-panel repo-grading">
      <h2>Grading</h2>
      {phase === "running" ? (
        <p>Your files are frozen. Running the visible and hidden tests in your browser…</p>
      ) : null}
      {phase === "posting" && grade.isPending ? <p>Scoring…</p> : null}
      {phase === "load-failed" ? (
        <>
          <p className="prep-error" role="alert">
            {loadError}
          </p>
          <button className="prep-next" type="button" onClick={() => void runSuites()}>
            Try loading Python again
          </button>
        </>
      ) : null}
      {grade.isError ? (
        <>
          <p className="prep-error" role="alert">
            {apiErrorMessage(grade.error) || "Could not save the grade."}
          </p>
          <button className="prep-next" type="button" onClick={() => void runSuites()}>
            Run the grading again
          </button>
        </>
      ) : null}
    </section>
  );
}
