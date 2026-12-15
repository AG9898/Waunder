import { QueryClientProvider } from "@tanstack/react-query";
import { fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { RouterProvider, createMemoryRouter } from "react-router";
import { beforeEach, describe, expect, it, vi } from "vitest";

import { createQueryClient } from "../../api/query-client";
import { routes } from "../../routes";
import { apiHandlers } from "../../test/handlers";
import { delay } from "msw";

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

let writes: { key: string; body: unknown }[] = [];

beforeEach(() => {
  writes = [];
  server.events.removeAllListeners();
  server.events.on("request:start", async ({ request }) => {
    if (request.method === "GET") return;
    const key = `${request.method} ${new URL(request.url).pathname}`;
    const text = await request.clone().text();
    writes.push({ key, body: text === "" ? null : JSON.parse(text) });
  });
});

function renderAt(path: string) {
  const router = createMemoryRouter(routes, { initialEntries: [path] });
  const view = render(
    <QueryClientProvider client={createQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return { router, ...view };
}

describe("Blind 75 checklist", () => {
  it("shows progress, categories in order, and each problem's difficulty, links and status", async () => {
    const { container } = renderAt("/prep/problems");

    expect(await screen.findByText("Blind 75 solved")).toBeInTheDocument();
    const headline = container.querySelector(".prep-progress-headline");
    expect(headline?.textContent).toContain("1/75");
    expect(screen.getByRole("progressbar")).toHaveAttribute("aria-valuenow", "1");
    expect(screen.getByText("Attempted: 1")).toBeInTheDocument();

    const groups = [...container.querySelectorAll(".prep-problem-group > summary")].map(
      (summary) => summary.firstChild?.textContent,
    );
    expect(groups).toEqual(["Arrays & Hashing", "Sliding Window", "My other problems"]);

    const twoSum = screen.getByRole("link", { name: "Two Sum" }).closest("li");
    expect(twoSum).not.toBeNull();
    const row = within(twoSum as HTMLElement);
    expect(row.getByText("Easy")).toHaveClass("repo-difficulty--easy");
    expect(row.getByRole("link", { name: "LeetCode" })).toHaveAttribute(
      "href",
      "https://leetcode.com/problems/two-sum/",
    );
    expect(row.getByRole("link", { name: "NeetCode" })).toHaveAttribute("target", "_blank");
    expect(row.getByLabelText("Status for Two Sum")).toHaveValue("solved");
    expect(screen.getByRole("link", { name: "Two Sum" })).toHaveAttribute(
      "href",
      "/prep/problems/two-sum",
    );

    // The owner's own problem sits in its own group, with its own link and no LeetCode/NeetCode.
    const koko = within(screen.getByRole("link", { name: "Koko Eating Bananas" }).closest("li")!);
    expect(koko.getByRole("link", { name: "Link" })).toHaveAttribute(
      "href",
      "https://leetcode.com/problems/koko-eating-bananas/",
    );
    expect(koko.queryByRole("link", { name: "LeetCode" })).toBeNull();
    expect(writes).toEqual([]);
  });

  it("saves a status change with one PATCH and refetches the list", async () => {
    let gets = 0;
    server.events.on("request:start", ({ request }) => {
      if (request.method === "GET" && new URL(request.url).pathname === "/api/prep/problems")
        gets += 1;
    });
    renderAt("/prep/problems");
    const select = await screen.findByLabelText("Status for Contains Duplicate");

    fireEvent.change(select, { target: { value: "attempted" } });

    await waitFor(() => expect(gets).toBe(2));
    expect(writes).toEqual([
      {
        key: "PATCH /api/prep/problems/contains-duplicate",
        body: { problem: { status: "attempted" } },
      },
    ]);
  });

  it("shows a failed status write and does not retry it", async () => {
    server.use(
      http.patch("/api/prep/problems/:slug", () =>
        HttpResponse.json(
          { error: { code: "boom", message: "Database unavailable" } },
          { status: 500 },
        ),
      ),
    );
    renderAt("/prep/problems");
    fireEvent.change(await screen.findByLabelText("Status for Contains Duplicate"), {
      target: { value: "solved" },
    });

    expect(await screen.findByRole("alert")).toHaveTextContent("Database unavailable");
    await delay(100);
    expect(writes).toHaveLength(1);
    expect(screen.getByLabelText("Status for Contains Duplicate")).toHaveValue("not_started");
  });
});

describe("problem editor", () => {
  // A problem that has notes opens them rendered, so editing them starts with one click.
  async function openNotes() {
    fireEvent.click(await screen.findByRole("button", { name: "Edit" }));
    return screen.getByLabelText("Notes (Markdown)");
  }

  it("autosaves notes and solution together after a pause, then shows Saved", async () => {
    renderAt("/prep/problems/two-sum");

    const notes = await openNotes();
    expect(notes).toHaveValue("Use a dict of value to index.");
    const code = await screen.findByLabelText("Edit two-sum.py");

    fireEvent.change(notes, { target: { value: "One pass with a dict." } });
    fireEvent.change(code, { target: { value: "def two_sum():\n    return []\n" } });
    expect(screen.getByText("Unsaved")).toBeInTheDocument();
    expect(writes).toEqual([]);

    await waitFor(() => expect(screen.getByText("Saved")).toBeInTheDocument(), { timeout: 3000 });
    expect(writes).toEqual([
      {
        key: "PATCH /api/prep/problems/two-sum",
        body: {
          problem: {
            status: "solved",
            notes: "One pass with a dict.",
            solution: "def two_sum():\n    return []\n",
          },
        },
      },
    ]);
  });

  it("opens notes rendered, and toggles to the textarea and back", async () => {
    renderAt("/prep/problems/two-sum");

    expect(await screen.findByText("Use a dict of value to index.")).toHaveClass(
      "repo-rich-para",
    );
    expect(screen.queryByLabelText("Notes (Markdown)")).toBeNull();

    fireEvent.click(screen.getByRole("button", { name: "Edit" }));
    expect(screen.getByLabelText("Notes (Markdown)")).toHaveValue(
      "Use a dict of value to index.",
    );

    fireEvent.click(screen.getByRole("button", { name: "Preview" }));
    expect(screen.getByText("Use a dict of value to index.")).toHaveClass("repo-rich-para");
  });

  it("shows a failed autosave with a manual Save button and never retries on its own", async () => {
    let fail = true;
    server.use(
      http.patch("/api/prep/problems/:slug", async ({ request }) => {
        if (fail) {
          return HttpResponse.json(
            { error: { code: "x", message: "Save failed" } },
            { status: 500 },
          );
        }
        const body = (await request.json()) as { problem: object };
        return HttpResponse.json({ problem: { slug: "two-sum", ...body.problem } });
      }),
    );
    renderAt("/prep/problems/two-sum");

    fireEvent.change(await openNotes(), { target: { value: "draft" } });
    expect(await screen.findByText("Not saved", {}, { timeout: 3000 })).toBeInTheDocument();
    expect(screen.getByRole("alert")).toHaveTextContent("Save failed");
    await delay(1800);
    expect(writes).toHaveLength(1);

    fail = false;
    fireEvent.click(screen.getByRole("button", { name: "Save" }));
    await waitFor(() => expect(screen.getByText("Saved")).toBeInTheDocument());
    expect(writes).toHaveLength(2);
  }, 10_000);

  it("edits and deletes a problem of the owner's own", async () => {
    const { router } = renderAt("/prep/problems/koko-eating-bananas");

    expect(await screen.findByLabelText("Problem name")).toHaveValue("Koko Eating Bananas");
    fireEvent.click(screen.getByRole("button", { name: "Delete this problem" }));
    fireEvent.click(screen.getByRole("button", { name: "Delete for good" }));

    await waitFor(() => expect(router.state.location.pathname).toBe("/prep/problems"));
    expect(writes).toEqual([{ key: "DELETE /api/prep/problems/koko-eating-bananas", body: null }]);
  });

  it("does not offer delete for a Blind 75 problem", async () => {
    renderAt("/prep/problems/two-sum");
    await openNotes();
    expect(screen.queryByRole("button", { name: "Delete this problem" })).toBeNull();
    expect(screen.queryByLabelText("Problem name")).toBeNull();
  });
});

describe("add a problem", () => {
  it("requires a name, then creates the problem and opens it", async () => {
    const { router } = renderAt("/prep/problems/new");

    fireEvent.click(await screen.findByRole("button", { name: "Add problem" }));
    expect(screen.getByRole("alert")).toHaveTextContent("Give the problem a name first.");
    expect(writes).toEqual([]);

    fireEvent.change(screen.getByLabelText("Problem name"), { target: { value: "  Koko  " } });
    fireEvent.change(screen.getByLabelText("Difficulty (optional)"), {
      target: { value: "medium" },
    });
    fireEvent.change(screen.getByLabelText("Status"), { target: { value: "attempted" } });
    fireEvent.change(screen.getByLabelText("Edit new-problem.py"), { target: { value: "pass" } });
    fireEvent.click(screen.getByRole("button", { name: "Add problem" }));

    await waitFor(() => expect(router.state.location.pathname).toBe("/prep/problems/new-problem"));
    expect(writes).toEqual([
      {
        key: "POST /api/prep/problems",
        body: {
          problem: {
            status: "attempted",
            notes: "",
            solution: "pass",
            title: "Koko",
            url: "",
            difficulty: "medium",
            category: "",
          },
        },
      },
    ]);
  });
});
