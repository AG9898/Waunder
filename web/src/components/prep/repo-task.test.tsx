import { QueryClientProvider } from "@tanstack/react-query";
import { fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { RouterProvider, createMemoryRouter } from "react-router";
import { beforeEach, describe, expect, it, vi } from "vitest";

import { createQueryClient } from "../../api/query-client";
import type { PrepAttempt, RepoTaskResult } from "../../api/schemas";
import { PythonRunnerContext } from "../../lib/pyodide/runner-context";
import type { PythonRunner, TestRun } from "../../lib/pyodide/runner";
import { routes } from "../../routes";
import { apiHandlers, prepRepoTaskAttempt } from "../../test/handlers";
import { HttpResponse, http, installMockApi } from "../../test/msw";

// CodeMirror needs layout jsdom does not have; a textarea keeps the same value/onChange contract.
vi.mock("./code-editor", () => ({
  CodeEditor: ({
    path,
    value,
    onChange,
  }: {
    path: string;
    value: string;
    onChange: (v: string) => void;
  }) => (
    <textarea
      aria-label={`Edit ${path}`}
      value={value}
      onChange={(event) => onChange(event.target.value)}
    />
  ),
}));

const server = installMockApi(...apiHandlers());

let bodies: Record<string, unknown[]> = {};
let runs: { target: string; hidden: Record<string, string> }[] = [];

beforeEach(() => {
  bodies = {};
  runs = [];
  server.events.removeAllListeners();
  server.events.on("request:start", async ({ request }) => {
    if (request.method === "GET") return;
    const key = `${request.method} ${new URL(request.url).pathname}`;
    (bodies[key] ??= []).push(await request.clone().json());
  });
});

const visibleRun: TestRun = {
  exit_code: 1,
  tests: [
    { nodeid: "tests/test_ops.py::test_add", outcome: "failed", message: "assert 0 == 4" },
    { nodeid: "tests/test_ops.py::test_mul", outcome: "passed", message: "" },
  ],
  output: "1 failed, 1 passed",
};

function fakeRunner(): PythonRunner {
  return {
    warm: () => undefined,
    dispose: () => undefined,
    // The repository task never runs a bare snippet; only the checklist's Run button does.
    exec: () => Promise.reject(new Error("exec is not used by the repository task")),
    run: (_files, target, hidden = {}) => {
      runs.push({ target, hidden });
      return Promise.resolve(
        target === "hidden"
          ? {
              exit_code: 0,
              tests: [{ nodeid: "_hidden/test_h.py::test_b1_add", outcome: "passed", message: "" }],
              output: "",
            }
          : visibleRun,
      );
    },
  };
}

function renderAt(path: string) {
  const router = createMemoryRouter(routes, { initialEntries: [path] });
  const view = render(
    <PythonRunnerContext.Provider value={fakeRunner}>
      <QueryClientProvider client={createQueryClient()}>
        <RouterProvider router={router} />
      </QueryClientProvider>
    </PythonRunnerContext.Provider>,
  );
  return { ...view, router };
}

function serve(attempt: PrepAttempt | Record<string, unknown>) {
  server.use(http.get("/api/prep/attempts/:id", () => HttpResponse.json({ attempt })));
}

describe("repository task: starting", () => {
  it("requires choosing a scenario and opting in to an assistant mode before starting", async () => {
    server.use(
      http.post("/api/prep/attempts", () =>
        HttpResponse.json({ attempt: prepRepoTaskAttempt }, { status: 201 }),
      ),
    );
    const { router } = renderAt("/prep");

    const start = await screen.findByRole("button", { name: "Start the 60-minute task" });
    expect(start).toBeDisabled();
    fireEvent.click(screen.getByRole("radio", { name: /Job queue/ }));
    expect(start).toBeDisabled();
    fireEvent.click(screen.getByRole("radio", { name: /Can edit files/ }));
    expect(start).toBeEnabled();
    fireEvent.click(start);

    await waitFor(() => expect(router.state.location.pathname).toBe("/prep/9"));
    expect(bodies["POST /api/prep/attempts"]).toEqual([
      { attempt: { kind: "repo_task", scenario: "fx-queue", assistant_mode: "edit" } },
    ]);
  });
});

describe("repository task: the IDE", () => {
  it("shows the task, edits and autosaves a file, and runs the visible tests", async () => {
    serve(prepRepoTaskAttempt);
    renderAt("/prep/9");

    expect(await screen.findByText("Fix add.")).toBeInTheDocument();
    expect(screen.getByText("Chat-only assistant")).toBeInTheDocument();

    fireEvent.click(screen.getByRole("button", { name: "calc/ops.py" }));
    const editor = screen.getByLabelText("Edit calc/ops.py");
    fireEvent.change(editor, { target: { value: "def add(a, b):\n    return a + b\n" } });
    expect(screen.getByText("Unsaved")).toBeInTheDocument();

    await waitFor(() => expect(bodies["PATCH /api/prep/attempts/9"]).toHaveLength(1), {
      timeout: 3000,
    });
    expect(bodies["PATCH /api/prep/attempts/9"]?.[0]).toEqual({
      attempt: {
        responses: {
          files: {
            "calc/ops.py": "def add(a, b):\n    return a + b\n",
            "tests/test_ops.py": "from calc.ops import add\n",
          },
          test_runs: 0,
        },
      },
    });

    fireEvent.click(screen.getByRole("button", { name: "Run tests" }));
    expect(await screen.findByText("1 passed, 1 failing")).toBeInTheDocument();
    expect(screen.getByText("test_add")).toBeInTheDocument();
    expect(runs).toEqual([{ target: "visible", hidden: {} }]);
  });

  it("sends the open file with each message and applies the editing assistant's rewrites", async () => {
    serve({ ...prepRepoTaskAttempt, assistant_mode: "edit" });
    server.use(
      http.post("/api/prep/attempts/:id/assistant", () =>
        HttpResponse.json({
          reply: "Fixed it:\n```python\nreturn a + b\n```",
          edits: [{ path: "calc/ops.py", content: "def add(a, b):\n    return a + b\n" }],
          files: {},
        }),
      ),
    );
    renderAt("/prep/9");

    fireEvent.click(await screen.findByRole("button", { name: "calc/ops.py" }));
    fireEvent.change(screen.getByLabelText("Message the assistant"), {
      target: { value: "Fix add please" },
    });
    fireEvent.click(screen.getByRole("button", { name: "Send" }));

    expect(await screen.findByText("Edited calc/ops.py")).toBeInTheDocument();
    expect(screen.getByText("return a + b", { selector: "code" })).toBeInTheDocument();
    expect(screen.getByLabelText("Edit calc/ops.py")).toHaveValue(
      "def add(a, b):\n    return a + b\n",
    );
    const sent = bodies["POST /api/prep/attempts/9/assistant"]?.[0] as Record<string, unknown>;
    expect(sent).toMatchObject({ message: "Fix add please", open_file: "calc/ops.py" });
    expect(Object.keys(sent.files as object)).toEqual(["calc/ops.py", "tests/test_ops.py"]);
  });

  it("asks for confirmation before submitting and never shows hidden tests or answers", async () => {
    serve(prepRepoTaskAttempt);
    renderAt("/prep/9");
    await screen.findByText("Fix add.");

    fireEvent.click(screen.getByRole("button", { name: "Submit" }));
    expect(bodies["POST /api/prep/attempts/9/submit"]).toBeUndefined();
    expect(screen.getByRole("button", { name: "Submit for grading" })).toBeInTheDocument();
    expect(document.body.textContent).not.toMatch(/root cause|reference fix|test_b1/i);
  });
});

describe("repository task: grading", () => {
  it("runs both suites on the frozen files and reports them for scoring", async () => {
    serve({
      ...prepRepoTaskAttempt,
      status: "grading",
      hidden_tests: { "test_h.py": "def test_b1_add(): pass" },
    });
    renderAt("/prep/9");

    await waitFor(() => expect(bodies["POST /api/prep/attempts/9/grade"]).toHaveLength(1));
    expect(runs.map((r) => r.target)).toEqual(["visible", "hidden"]);
    expect(runs[1]?.hidden).toEqual({ "test_h.py": "def test_b1_add(): pass" });
    expect(bodies["POST /api/prep/attempts/9/grade"]?.[0]).toEqual({
      attempt: {
        results: {
          visible: visibleRun.tests,
          hidden: [{ nodeid: "_hidden/test_h.py::test_b1_add", outcome: "passed", message: "" }],
        },
      },
    });
  });
});

describe("repository task: review", () => {
  const result: RepoTaskResult = {
    score: 66.7,
    verdict: { band: "borderline", label: "Borderline", summary: "Partly fixed." },
    scenario: {
      slug: "fx-calc",
      title: "Calculator service",
      difficulty: "easy",
      prompt: "Fix add.",
    },
    assistant_mode: "read_only",
    overtime: false,
    collection_error: false,
    solved: 1,
    total: 2,
    behaviours: [
      {
        id: "b2",
        kind: "bug",
        title: "Multiplication adds",
        symptom: "mul(3, 3) is 6",
        root_cause: "mul uses plus",
        fix_notes: "Use times.",
        passed: 0,
        total: 1,
        solved: false,
        tests: [{ name: "test_b2_mul", outcome: "failed", message: "assert 6 == 9" }],
      },
    ],
    regressions: { passed: 2, total: 2, broken: [] },
    visible: { passed: 1, total: 1, failing: [] },
    test_runs: 3,
    assistant_messages: 1,
    red_flags: [],
    your_changes: [
      {
        path: "calc/ops.py",
        status: "modified",
        added: 1,
        removed: 1,
        diff: "@@ -2 +2 @@\n-    return a - b\n+    return a + b",
      },
    ],
    reference_changes: [],
    review: {
      status: "pending",
      error: "",
      model: "",
      summary: "",
      behaviours: [],
      process: "",
      ai_collaboration: { rating: 0, went_well: [], improve: [] },
      code_quality: "",
      next_time: [],
    },
  };

  it("shows the score, each issue's root cause, and the diff while the written review is pending", async () => {
    serve({ ...prepRepoTaskAttempt, status: "completed", result, repo_result: undefined });
    server.use(
      http.get("/api/prep/attempts/:id/report", () => HttpResponse.json({ report: "# md" })),
    );
    renderAt("/prep/9");

    expect(await screen.findByText("66.7%")).toBeInTheDocument();
    expect(screen.getByText("mul uses plus")).toBeInTheDocument();
    expect(screen.getByText(/Writing the review/)).toBeInTheDocument();
    const diff = document.querySelector(".repo-diff") as HTMLElement;
    expect(diff.querySelector(".repo-diff-line--add")?.textContent).toBe("+    return a + b\n");
    expect(within(diff).getAllByText(/return a/)).toHaveLength(2);
    expect(
      await screen.findByRole("button", { name: "Copy review as Markdown" }),
    ).toBeInTheDocument();
  });
});
