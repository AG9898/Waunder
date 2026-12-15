/**
 * CodeMirror 6 editor for one workspace file. The parent owns the text: typing reports every
 * change through `onChange`, and a new `value` from outside (an assistant edit, a file reset,
 * a tidy) replaces the document. Switching `path` starts a fresh editor state for that file.
 *
 * Editing behaviour is tuned for the Python the owner actually writes here: Tab indents (and
 * Shift-Tab outdents) by four spaces instead of leaving the field, Enter keeps Python's block
 * indentation, and brackets and quotes close themselves. The colours come from the app's own
 * tokens so the editor belongs to the page rather than shipping CodeMirror's default palette.
 */
import { indentWithTab } from "@codemirror/commands";
import { python } from "@codemirror/lang-python";
import { HighlightStyle, indentUnit, syntaxHighlighting } from "@codemirror/language";
import { EditorState } from "@codemirror/state";
import { EditorView, keymap } from "@codemirror/view";
import { tags } from "@lezer/highlight";
import { basicSetup } from "codemirror";
import { useEffect, useRef } from "react";

import { INDENT } from "../../lib/python-format";

const theme = EditorView.theme({
  "&": {
    color: "var(--color-ink)",
    backgroundColor: "var(--color-surface)",
    fontSize: "13px",
  },
  "&.cm-focused": { outline: "none" },
  ".cm-content": {
    fontFamily: "var(--font-mono)",
    padding: "var(--space-2) 0",
    caretColor: "var(--color-accent-strong)",
  },
  ".cm-gutters": {
    backgroundColor: "var(--color-surface)",
    color: "var(--color-ink-faint)",
    border: "none",
    borderRight: "1px solid var(--color-grid-line)",
    fontFamily: "var(--font-mono)",
    fontSize: "12px",
  },
  ".cm-activeLine": { backgroundColor: "var(--color-row-hover)" },
  ".cm-activeLineGutter": {
    backgroundColor: "var(--color-row-hover)",
    color: "var(--color-ink-soft)",
  },
  ".cm-selectionBackground, &.cm-focused .cm-selectionBackground, .cm-content ::selection": {
    backgroundColor: "var(--color-accent-soft)",
  },
  "&.cm-focused .cm-cursor": { borderLeftColor: "var(--color-accent-strong)" },
  ".cm-matchingBracket, &.cm-focused .cm-matchingBracket": {
    backgroundColor: "var(--color-accent-soft)",
    outline: "1px solid var(--color-accent)",
    color: "inherit",
  },
  ".cm-nonmatchingBracket": { backgroundColor: "var(--color-danger-soft)" },
  ".cm-tooltip": {
    border: "1px solid var(--color-border)",
    backgroundColor: "var(--color-surface)",
    borderRadius: "var(--radius-control)",
    boxShadow: "var(--shadow-md)",
  },
  ".cm-tooltip-autocomplete ul li[aria-selected]": {
    backgroundColor: "var(--color-accent-soft)",
    color: "var(--color-accent-ink)",
  },
});

const highlight = HighlightStyle.define([
  { tag: [tags.keyword, tags.moduleKeyword], color: "var(--color-accent-strong)", fontWeight: "600" },
  { tag: [tags.controlKeyword, tags.operatorKeyword], color: "var(--color-danger)", fontWeight: "600" },
  { tag: [tags.definitionKeyword, tags.self], color: "var(--color-accent-strong)" },
  { tag: [tags.function(tags.variableName), tags.function(tags.definition(tags.variableName))], color: "var(--color-warning-ink)" },
  { tag: [tags.className, tags.typeName, tags.namespace], color: "var(--color-warning-ink)", fontWeight: "600" },
  { tag: [tags.string, tags.special(tags.string)], color: "var(--color-success)" },
  { tag: [tags.number, tags.bool, tags.null, tags.atom], color: "var(--color-warning-ink)" },
  { tag: [tags.comment, tags.lineComment, tags.blockComment], color: "var(--color-ink-faint)", fontStyle: "italic" },
  { tag: [tags.operator, tags.punctuation, tags.bracket], color: "var(--color-ink-soft)" },
  { tag: tags.propertyName, color: "var(--color-ink)" },
  { tag: tags.invalid, color: "var(--color-danger)" },
]);

export function CodeEditor({
  path,
  value,
  onChange,
}: {
  path: string;
  value: string;
  onChange: (next: string) => void;
}) {
  const host = useRef<HTMLDivElement>(null);
  const view = useRef<EditorView | null>(null);
  const latestChange = useRef(onChange);
  const initialValue = useRef(value);

  useEffect(() => {
    latestChange.current = onChange;
    initialValue.current = value;
  });

  useEffect(() => {
    if (host.current === null) return;
    const editor = new EditorView({
      parent: host.current,
      state: EditorState.create({
        doc: initialValue.current,
        extensions: [
          // Before basicSetup: an earlier keymap wins, so Tab indents rather than doing
          // whatever a later binding might claim.
          keymap.of([indentWithTab]),
          basicSetup,
          indentUnit.of(INDENT),
          ...(path.endsWith(".py") ? [python()] : []),
          theme,
          syntaxHighlighting(highlight),
          EditorView.lineWrapping,
          EditorView.updateListener.of((update) => {
            if (update.docChanged) latestChange.current(update.state.doc.toString());
          }),
          EditorView.contentAttributes.of({ "aria-label": `Edit ${path}` }),
        ],
      }),
    });
    view.current = editor;
    return () => {
      editor.destroy();
      view.current = null;
    };
  }, [path]);

  useEffect(() => {
    const editor = view.current;
    if (editor === null) return;
    const current = editor.state.doc.toString();
    if (current !== value) {
      editor.dispatch({ changes: { from: 0, to: current.length, insert: value } });
    }
  }, [value]);

  return <div className="repo-editor" ref={host} />;
}
