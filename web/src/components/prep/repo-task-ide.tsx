/**
 * The practice IDE for an in-progress repository task: file list, editor, the task prompt,
 * a visible-test runner (Pyodide, in the browser) and the assistant chat. Files autosave to
 * Rails; the assistant goes through Rails (which holds the OpenRouter key and the transcript).
 * Submitting freezes the files; the grader then runs the hidden tests.
 */
import { useMutation, useQueryClient } from "@tanstack/react-query";
import { useEffect, useRef, useState } from "react";

import { askRepoTaskAssistant, savePrepResponses, submitPrepAttempt } from "../../api/endpoints";
import { apiErrorMessage } from "../../api/errors";
import { queryKeys } from "../../api/keys";
import type { PrepAttempt, RepoTaskTranscriptEntry } from "../../api/schemas";
import { formatClock, paragraphs, secondsUntil } from "../../lib/prep";
import { usePythonRunner } from "../../lib/pyodide/runner-context";
import type { TestRun } from "../../lib/pyodide/runner";
import {
  DIFFICULTY_LABELS,
  MODE_LABELS,
  TASK_TAB,
  isTestPath,
  sortFilePaths,
  splitNodeId,
  summarizeRun,
} from "../../lib/repo-task";
import { CodeEditor } from "./code-editor";
import { RichText } from "./rich-text";

const AUTOSAVE_MS = 1500;

type SaveState = "saved" | "unsaved" | "saving" | "error";

export function RepoTaskIde({ attempt }: { attempt: PrepAttempt }) {
  const queryClient = useQueryClient();
  const runner = usePythonRunner();
  const [files, setFiles] = useState(() => attempt.files);
  const [openPath, setOpenPath] = useState(TASK_TAB);
  const [testRuns, setTestRuns] = useState(attempt.test_runs);
  const [transcript, setTranscript] = useState<RepoTaskTranscriptEntry[]>(() => attempt.transcript);
  const [draft, setDraft] = useState("");
  const [side, setSide] = useState<"assistant" | "tests">("assistant");
  const [run, setRun] = useState<TestRun | null>(null);
  const [runError, setRunError] = useState("");
  const [running, setRunning] = useState(false);
  const [saveState, setSaveState] = useState<SaveState>("saved");
  const [armed, setArmed] = useState(false);
  const [now, setNow] = useState(() => Date.now());
  const latest = useRef({ files, testRuns });
  const dirty = useRef(false);
  const autoSubmitted = useRef(false);

  const submit = useMutation({
    mutationFn: () =>
      submitPrepAttempt(attempt.id, {
        files: latest.current.files,
        test_runs: latest.current.testRuns,
      }),
    onSuccess: async (next) => {
      queryClient.setQueryData(queryKeys.prep.attempt(attempt.id), next);
      await queryClient.invalidateQueries({ queryKey: queryKeys.prep.overview() });
    },
  });
  const submitRef = useRef(submit.mutate);

  const ask = useMutation({
    mutationFn: ({ message, openFile }: { message: string; openFile: string }) =>
      askRepoTaskAssistant(attempt.id, {
        message,
        open_file: openFile,
        files: latest.current.files,
      }),
    onSuccess: (reply, { message, openFile }) => {
      const at = new Date().toISOString();
      setTranscript((current) => [
        ...current,
        { role: "user", text: message, open_file: openFile, edits: [], at },
        {
          role: "assistant",
          text: reply.reply,
          open_file: "",
          edits: reply.edits.map((e) => e.path),
          at,
        },
      ]);
      if (reply.edits.length > 0) {
        setFiles((current) => ({
          ...current,
          ...Object.fromEntries(reply.edits.map((edit) => [edit.path, edit.content])),
        }));
      }
      setDraft("");
    },
  });

  useEffect(() => {
    latest.current = { files, testRuns };
    submitRef.current = submit.mutate;
  });

  // Debounced autosave of the working copy. A failed save is shown, never retried by itself:
  // the next edit saves again.
  useEffect(() => {
    if (!dirty.current) return;
    const timer = window.setTimeout(() => {
      dirty.current = false;
      setSaveState("saving");
      savePrepResponses(attempt.id, { files, test_runs: testRuns }).then(
        () => setSaveState(dirty.current ? "unsaved" : "saved"),
        () => setSaveState("error"),
      );
    }, AUTOSAVE_MS);
    return () => window.clearTimeout(timer);
  }, [attempt.id, files, testRuns]);

  useEffect(() => {
    const id = window.setInterval(() => {
      const at = Date.now();
      setNow(at);
      const left = secondsUntil(attempt.deadline_at, at);
      if (left !== null && left <= 0 && !autoSubmitted.current) {
        autoSubmitted.current = true;
        submitRef.current();
      }
    }, 1000);
    return () => window.clearInterval(id);
  }, [attempt.deadline_at]);

  function markDirty() {
    dirty.current = true;
    setSaveState("unsaved");
  }

  function updateFile(path: string, text: string) {
    if (files[path] === text) return;
    setFiles((current) => ({ ...current, [path]: text }));
    markDirty();
  }

  async function runTests() {
    setRunning(true);
    setRunError("");
    setSide("tests");
    try {
      const result = await runner.run(files, "visible");
      setRun(result);
      setTestRuns((n) => n + 1);
      markDirty();
    } catch (error) {
      setRunError(error instanceof Error ? error.message : String(error));
    } finally {
      setRunning(false);
    }
  }

  function send() {
    const message = draft.trim();
    if (message === "" || ask.isPending) return;
    ask.mutate({ message, openFile: openPath === TASK_TAB ? "" : openPath });
  }

  const left = secondsUntil(attempt.deadline_at, now);
  const paths = sortFilePaths(Object.keys(files));
  const summary = run ? summarizeRun(run) : null;
  const editMode = attempt.assistant_mode === "edit";

  return (
    <div className="repo-ide">
      <div className="repo-ide-bar">
        <span className="repo-ide-title">
          {attempt.task.title}
          <span className={`repo-difficulty repo-difficulty--${attempt.task.difficulty}`}>
            {DIFFICULTY_LABELS[attempt.task.difficulty] ?? attempt.task.difficulty}
          </span>
          <span className="repo-mode">
            {MODE_LABELS[attempt.assistant_mode] ?? attempt.assistant_mode}
          </span>
        </span>
        <span className={`repo-save repo-save--${saveState}`} aria-live="polite">
          {saveState === "saved"
            ? "Saved"
            : saveState === "saving"
              ? "Saving…"
              : saveState === "unsaved"
                ? "Unsaved"
                : "Not saved"}
        </span>
        <span className={`prep-clock${left !== null && left < 300 ? " is-low" : ""}`}>
          {left === null ? "" : `${formatClock(Math.max(0, left))} left`}
        </span>
        <button
          className="repo-run"
          type="button"
          disabled={running}
          onClick={() => void runTests()}
        >
          {running ? "Running…" : "Run tests"}
        </button>
        {armed ? (
          <span className="repo-submit-confirm">
            <button
              className="prep-next"
              type="button"
              disabled={submit.isPending}
              onClick={() => submit.mutate()}
            >
              {submit.isPending ? "Submitting…" : "Submit for grading"}
            </button>
            <button className="repo-cancel" type="button" onClick={() => setArmed(false)}>
              Keep working
            </button>
          </span>
        ) : (
          <button className="repo-submit" type="button" onClick={() => setArmed(true)}>
            Submit
          </button>
        )}
      </div>
      {submit.isError ? (
        <p className="prep-error" role="alert">
          {apiErrorMessage(submit.error) ||
            "Could not submit. Your files are still here; try again."}
        </p>
      ) : null}

      <div className="repo-ide-main">
        <nav className="repo-files" aria-label="Files">
          <button
            type="button"
            className={`repo-file repo-file--task${openPath === TASK_TAB ? " is-open" : ""}`}
            onClick={() => setOpenPath(TASK_TAB)}
          >
            Task
          </button>
          {paths.map((path) => (
            <button
              key={path}
              type="button"
              className={`repo-file${isTestPath(path) ? " repo-file--test" : ""}${openPath === path ? " is-open" : ""}${files[path] !== attempt.starter[path] ? " is-changed" : ""}`}
              onClick={() => setOpenPath(path)}
              title={path}
            >
              {path}
            </button>
          ))}
        </nav>

        <section className="repo-pane">
          {openPath === TASK_TAB ? (
            <div className="repo-task-prompt">
              <RichText text={attempt.task.prompt} />
            </div>
          ) : (
            <>
              <div className="repo-pane-head">
                <code>{openPath}</code>
                {attempt.starter[openPath] !== undefined &&
                files[openPath] !== attempt.starter[openPath] ? (
                  <button
                    type="button"
                    className="repo-link-button"
                    onClick={() => updateFile(openPath, attempt.starter[openPath] ?? "")}
                  >
                    Reset file
                  </button>
                ) : null}
              </div>
              <CodeEditor
                path={openPath}
                value={files[openPath] ?? ""}
                onChange={(text) => updateFile(openPath, text)}
              />
            </>
          )}
        </section>

        <section className="repo-side">
          <div className="repo-tabs" role="tablist">
            <button
              type="button"
              role="tab"
              aria-selected={side === "assistant"}
              className={side === "assistant" ? "is-active" : ""}
              onClick={() => setSide("assistant")}
            >
              Assistant
            </button>
            <button
              type="button"
              role="tab"
              aria-selected={side === "tests"}
              className={side === "tests" ? "is-active" : ""}
              onClick={() => setSide("tests")}
            >
              Tests{summary ? ` (${summary.passed}/${summary.total})` : ""}
            </button>
          </div>

          {side === "assistant" ? (
            <div className="repo-chat">
              <p className="repo-chat-note">
                {editMode
                  ? "It can see every file and rewrite files when you ask. Check what it changes."
                  : "It sees only the file you have open and cannot edit. Paste anything else it needs."}
              </p>
              <ol className="repo-chat-log">
                {transcript.map((entry, index) => (
                  <li key={index} className={`repo-msg repo-msg--${entry.role}`}>
                    {entry.role === "user" ? (
                      <>
                        {paragraphs(entry.text).map((para, p) => (
                          <p key={p}>{para}</p>
                        ))}
                        {entry.open_file ? (
                          <span className="repo-msg-meta">Open: {entry.open_file}</span>
                        ) : null}
                      </>
                    ) : (
                      <>
                        <RichText text={entry.text} />
                        {entry.edits.length > 0 ? (
                          <span className="repo-msg-meta repo-msg-edits">
                            Edited {entry.edits.join(", ")}
                          </span>
                        ) : null}
                      </>
                    )}
                  </li>
                ))}
                {ask.isPending ? (
                  <li className="repo-msg repo-msg--assistant repo-msg--pending">Thinking…</li>
                ) : null}
              </ol>
              {ask.isError ? (
                <p className="prep-error" role="alert">
                  {apiErrorMessage(ask.error) || "The assistant did not answer. Try again."}
                </p>
              ) : null}
              <div className="repo-chat-input">
                <textarea
                  aria-label="Message the assistant"
                  rows={3}
                  value={draft}
                  placeholder={
                    editMode ? "Ask, or tell it what to change…" : "Ask about the open file…"
                  }
                  onChange={(event) => setDraft(event.target.value)}
                  onKeyDown={(event) => {
                    if (event.key === "Enter" && (event.metaKey || event.ctrlKey)) {
                      event.preventDefault();
                      send();
                    }
                  }}
                />
                <button
                  className="prep-next"
                  type="button"
                  disabled={draft.trim() === "" || ask.isPending}
                  onClick={send}
                >
                  Send
                </button>
              </div>
            </div>
          ) : (
            <div className="repo-tests">
              {runError ? (
                <p className="prep-error" role="alert">
                  {runError}
                </p>
              ) : null}
              {running && run === null ? (
                <p className="prep-meta">Loading Python and running the visible tests…</p>
              ) : null}
              {run === null && !running && !runError ? (
                <p className="prep-meta">
                  Run the visible tests to see results here. Hidden tests run after you submit.
                </p>
              ) : null}
              {run !== null && summary !== null ? (
                <>
                  <p
                    className={`repo-run-summary${summary.failed > 0 ? " is-failing" : " is-passing"}`}
                  >
                    {summary.passed} passed, {summary.failed} failing
                  </p>
                  <ul className="repo-test-list">
                    {run.tests.map((test) => {
                      const { name, where } = splitNodeId(test.nodeid);
                      return (
                        <li key={test.nodeid} className={`repo-test repo-test--${test.outcome}`}>
                          <span className="repo-test-outcome">
                            {test.outcome === "passed" ? "✓" : "✗"}
                          </span>
                          <span className="repo-test-name">{name}</span>
                          <span className="repo-test-where">{where}</span>
                        </li>
                      );
                    })}
                  </ul>
                  <details className="repo-output">
                    <summary>pytest output</summary>
                    <pre className="repo-code">{run.output}</pre>
                  </details>
                </>
              ) : null}
            </div>
          )}
        </section>
      </div>
    </div>
  );
}
