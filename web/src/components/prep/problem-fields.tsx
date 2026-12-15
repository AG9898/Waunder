/**
 * The form fields shared by the problem editor and the "Add a problem" screen: status, the
 * custom-only details, and Markdown notes with a preview.
 */
import { useState } from "react";

import {
  PROBLEM_DIFFICULTIES,
  PROBLEM_DIFFICULTY_LABELS,
  PROBLEM_STATUSES,
  PROBLEM_STATUS_LABELS,
} from "../../lib/prep-problems";
import { RichText } from "./rich-text";

export interface ProblemFields {
  status: string;
  notes: string;
  solution: string;
  title: string;
  url: string;
  difficulty: string;
  category: string;
}

export function StatusField({
  value,
  onChange,
}: {
  value: string;
  onChange: (status: string) => void;
}) {
  return (
    <label className="prep-problem-field prep-problem-field--inline">
      <span>Status</span>
      <select value={value} onChange={(event) => onChange(event.target.value)}>
        {PROBLEM_STATUSES.map((status) => (
          <option key={status} value={status}>
            {PROBLEM_STATUS_LABELS[status]}
          </option>
        ))}
      </select>
    </label>
  );
}

export function CustomFields({
  fields,
  onChange,
}: {
  fields: ProblemFields;
  onChange: (patch: Partial<ProblemFields>) => void;
}) {
  return (
    <fieldset className="prep-problem-fields">
      <label className="prep-problem-field">
        <span>Problem name</span>
        <input
          type="text"
          required
          maxLength={200}
          value={fields.title}
          onChange={(event) => onChange({ title: event.target.value })}
        />
      </label>
      <label className="prep-problem-field">
        <span>Link (optional)</span>
        <input
          type="url"
          inputMode="url"
          placeholder="https://leetcode.com/problems/…"
          value={fields.url}
          onChange={(event) => onChange({ url: event.target.value })}
        />
      </label>
      <label className="prep-problem-field">
        <span>Difficulty (optional)</span>
        <select
          value={fields.difficulty}
          onChange={(event) => onChange({ difficulty: event.target.value })}
        >
          <option value="">Not set</option>
          {PROBLEM_DIFFICULTIES.map((difficulty) => (
            <option key={difficulty} value={difficulty}>
              {PROBLEM_DIFFICULTY_LABELS[difficulty]}
            </option>
          ))}
        </select>
      </label>
      <label className="prep-problem-field">
        <span>Category (optional)</span>
        <input
          type="text"
          maxLength={100}
          placeholder="e.g. Binary Search"
          value={fields.category}
          onChange={(event) => onChange({ category: event.target.value })}
        />
      </label>
    </fieldset>
  );
}

export function NotesField({
  value,
  onChange,
}: {
  value: string;
  onChange: (notes: string) => void;
}) {
  // Reading is the common case: notes are written once and re-read before every re-attempt,
  // so a problem that has notes opens rendered, and editing is one click away. A problem with
  // none opens in the textarea instead — there is nothing to preview and the owner came to type.
  const [preview, setPreview] = useState(() => value.trim() !== "");
  return (
    <section className="prep-problem-notes">
      <div className="prep-problem-notes-head">
        <h2 className="prep-subhead" id="prep-problem-notes-label">
          Notes (Markdown)
        </h2>
        <button type="button" aria-pressed={preview} onClick={() => setPreview((p) => !p)}>
          {preview ? "Edit" : "Preview"}
        </button>
      </div>
      {preview ? (
        value.trim() === "" ? (
          <p className="prep-problem-empty">No notes yet.</p>
        ) : (
          <RichText text={value} />
        )
      ) : (
        <textarea
          aria-labelledby="prep-problem-notes-label"
          rows={8}
          value={value}
          placeholder="Approach, complexity, what tripped you up…"
          onChange={(event) => onChange(event.target.value)}
        />
      )}
    </section>
  );
}
