/**
 * Complexity and reasoning for the saved solution, the written half of what a judge shows
 * after a submission. Rails reads the code through the LLM and caches the answer on the
 * problem, so this screen only asks for a fresh one when the owner presses the button.
 *
 * It deliberately does NOT say whether the solution is correct. Correctness comes from the
 * checks in the Run panel, which actually execute; a model's opinion presented beside real
 * test results would make the weaker signal look like the stronger one. What the model is
 * asked for instead is concerns — and those are labelled as concerns.
 *
 * An analysis of code the owner has since changed is shown with a warning rather than hidden:
 * the previous attempt's reasoning is still worth reading while writing the next one.
 */
import { useMutation, useQueryClient } from "@tanstack/react-query";

import { analysePrepProblem } from "../../api/endpoints";
import { apiErrorMessage } from "../../api/errors";
import { queryKeys } from "../../api/keys";
import type { PrepAnalysis } from "../../api/schemas";

export function SolutionAnalysis({
  slug,
  analysis,
  hasSolution,
}: {
  slug: string;
  analysis: PrepAnalysis | null;
  hasSolution: boolean;
}) {
  const queryClient = useQueryClient();
  const analyse = useMutation({
    mutationFn: () => analysePrepProblem(slug),
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: queryKeys.prep.problems() });
    },
  });

  return (
    <section className="prep-analysis">
      <div className="prep-run-head">
        <h2 className="prep-subhead">Complexity</h2>
        <button
          type="button"
          disabled={analyse.isPending || !hasSolution}
          onClick={() => analyse.mutate()}
        >
          {analyse.isPending ? "Reading…" : analysis === null ? "Analyse" : "Re-analyse"}
        </button>
      </div>

      {analyse.isError ? (
        <p className="prep-error" role="alert">
          {apiErrorMessage(analyse.error) || "Could not analyse this solution."}
        </p>
      ) : null}

      {analysis === null ? (
        <p className="prep-run-note">
          {hasSolution
            ? "Not analysed yet. This reads your code; it does not run it, and it never decides whether the solution is correct — that is what the checks above are for."
            : "Write a solution first."}
        </p>
      ) : (
        <>
          {analysis.stale ? (
            <p className="prep-analysis-stale">
              Your solution has changed since this was written. Re-analyse for the current code.
            </p>
          ) : null}
          <dl className="prep-complexity">
            <div className="prep-complexity-item">
              <dt>Time</dt>
              <dd>
                <code className="prep-big-o">{analysis.time_complexity || "—"}</code>
                {analysis.time_reasoning !== "" ? <span>{analysis.time_reasoning}</span> : null}
              </dd>
            </div>
            <div className="prep-complexity-item">
              <dt>Space</dt>
              <dd>
                <code className="prep-big-o">{analysis.space_complexity || "—"}</code>
                {analysis.space_reasoning !== "" ? <span>{analysis.space_reasoning}</span> : null}
              </dd>
            </div>
            {analysis.approach !== "" ? (
              <div className="prep-complexity-item">
                <dt>Approach</dt>
                <dd>
                  <span>{analysis.approach}</span>
                </dd>
              </div>
            ) : null}
          </dl>
          {analysis.concerns.length > 0 ? (
            <div className="prep-concerns">
              <h3 className="prep-subhead">Worth a second look</h3>
              <ul>
                {analysis.concerns.map((concern, index) => (
                  <li key={index}>{concern}</li>
                ))}
              </ul>
            </div>
          ) : (
            <p className="prep-run-note">No concerns raised. Your own checks are the real test.</p>
          )}
        </>
      )}
    </section>
  );
}
