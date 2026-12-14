/**
 * `/prep/problems/new`: add a problem outside the Blind 75. Saved once, on an explicit Add;
 * Rails picks the slug from the name and the editor takes over from there.
 */
import { useMutation, useQueryClient } from "@tanstack/react-query";
import { Suspense, lazy, useState, type FormEvent } from "react";
import { Link, useNavigate } from "react-router";

import { createPrepProblem } from "../../api/endpoints";
import { apiErrorMessage } from "../../api/errors";
import { queryKeys } from "../../api/keys";
import { AppChrome } from "../app-chrome";
import { Loading } from "../load-state";
import { CustomFields, NotesField, StatusField, type ProblemFields } from "./problem-fields";

const CodeEditor = lazy(() =>
  import("./code-editor").then((module) => ({ default: module.CodeEditor })),
);

const EMPTY: ProblemFields = {
  status: "not_started",
  notes: "",
  solution: "",
  title: "",
  url: "",
  difficulty: "",
  category: "",
};

export function PrepProblemNewScreen() {
  const queryClient = useQueryClient();
  const navigate = useNavigate();
  const [fields, setFields] = useState(EMPTY);
  const [missingTitle, setMissingTitle] = useState(false);
  const create = useMutation({
    mutationFn: (input: ProblemFields) =>
      createPrepProblem({ ...input, title: input.title.trim(), url: input.url.trim() }),
    onSuccess: async (problem) => {
      await queryClient.invalidateQueries({ queryKey: queryKeys.prep.problems() });
      void navigate(`/prep/problems/${problem.slug}`, { replace: true });
    },
  });

  function update(patch: Partial<ProblemFields>) {
    if (patch.title !== undefined && patch.title.trim() !== "") setMissingTitle(false);
    setFields((current) => ({ ...current, ...patch }));
  }

  function submit(event: FormEvent) {
    event.preventDefault();
    if (create.isPending) return;
    if (fields.title.trim() === "") {
      setMissingTitle(true);
      return;
    }
    create.mutate(fields);
  }

  return (
    <div className="prep prep-problem-page">
      <AppChrome />
      <p className="prep-back">
        <Link to="/prep/problems">← Blind 75 checklist</Link>
      </p>
      <h1>Add a problem</h1>
      {/* noValidate: the URL check belongs to Rails, whose message is shown below. */}
      <form className="prep-problem-form" noValidate onSubmit={submit}>
        <CustomFields fields={fields} onChange={update} />
        <StatusField value={fields.status} onChange={(status) => update({ status })} />
        <NotesField value={fields.notes} onChange={(notes) => update({ notes })} />
        <section className="prep-problem-code">
          <h2 className="prep-subhead">Solution (Python)</h2>
          <Suspense fallback={<Loading />}>
            <CodeEditor
              path="new-problem.py"
              value={fields.solution}
              onChange={(solution) => update({ solution })}
            />
          </Suspense>
        </section>
        {missingTitle ? (
          <p className="prep-error" role="alert">
            Give the problem a name first.
          </p>
        ) : null}
        {create.isError ? (
          <p className="prep-error" role="alert">
            {apiErrorMessage(create.error) || "Could not add the problem. Please try again."}
          </p>
        ) : null}
        <div className="prep-actions">
          <button className="prep-start" type="submit" disabled={create.isPending}>
            {create.isPending ? "Adding…" : "Add problem"}
          </button>
        </div>
      </form>
    </div>
  );
}
