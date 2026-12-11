import { QueryClientProvider } from "@tanstack/react-query";
import { fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { RouterProvider, createMemoryRouter } from "react-router";
import { beforeEach, describe, expect, it } from "vitest";

import { createQueryClient } from "../../api/query-client";
import type { PrepAttempt, PrepResult } from "../../api/schemas";
import { routes } from "../../routes";
import { apiHandlers, prepSimulationAttempt } from "../../test/handlers";
import { HttpResponse, http, installMockApi } from "../../test/msw";

const server = installMockApi(...apiHandlers());

let requests: string[] = [];
let submitted: unknown = null;

beforeEach(() => {
  requests = [];
  submitted = null;
  server.events.removeAllListeners();
  server.events.on("request:start", ({ request }) => {
    requests.push(`${request.method} ${new URL(request.url).pathname}`);
  });
});

const result: PrepResult = {
  kind: "work_simulation",
  score: 62.5,
  answered: 2,
  total: 2,
  overtime: false,
  verdict: { band: "at_risk", label: "Likely screened out", summary: "Study the reviews." },
  red_flags: [{ item_id: "sim-002", message: "Put the most urgent task at position 2." }],
  by_principle: [{ key: "dive_deep", name: "Dive Deep", items: 1, score: 25 }],
  by_type: [{ key: "choice", name: "Technical judgment", items: 1, score: 25 }],
  by_section: [],
  improvements: ["Dive Deep (25%): Read the exhibit before choosing."],
  items: [
    {
      id: "sim-001",
      type: "choice",
      type_name: "Technical judgment",
      channel: "dashboard",
      from: "Paging system",
      subject: "Latency alarm",
      context: "p99 latency doubled.",
      exhibit: "p99 1200ms",
      prompt: "What is the most likely cause?",
      principles: ["Dive Deep"],
      options: [
        {
          id: "a",
          text: "The cache was disabled",
          key_label: "Best answer",
          rationale: "The exhibit shows it.",
          your: null,
        },
        {
          id: "b",
          text: "Solar flares",
          key_label: "Incorrect",
          rationale: "No evidence.",
          your: "Your choice",
        },
      ],
      score: 0,
      outcome: "missed",
      flags: [],
      explanation: "Evidence beats stories.",
      takeaway: "Read the exhibit first.",
      section: "",
      text: "",
      statements: null,
      your_label: null,
      aligned_label: "",
      alignment: 0,
      impression: false,
      consistency_group: null,
      note: "",
    },
  ],
};

const completed: PrepAttempt = {
  ...prepSimulationAttempt,
  status: "completed",
  score: 62.5,
  verdict: "Likely screened out",
  band: "at_risk",
  completed_at: "2026-12-11T10:30:00Z",
  duration_seconds: 1800,
  items: [],
  result,
};

function renderAt(path: string) {
  const router = createMemoryRouter(routes, { initialEntries: [path] });
  const view = render(
    <QueryClientProvider client={createQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return { ...view, router };
}

describe("prep overview", () => {
  it("shows the three steps with the coding resources", async () => {
    renderAt("/prep");

    expect(await screen.findByRole("link", { name: "NeetCode" })).toHaveAttribute(
      "href",
      "https://neetcode.io/practice",
    );
    expect(screen.getByRole("heading", { name: /Work Simulation/ })).toBeInTheDocument();
    expect(screen.getByRole("heading", { name: /Work Style Surveys/ })).toBeInTheDocument();
  });

  it("starts an attempt and lands on its runner", async () => {
    const { router } = renderAt("/prep");

    const starts = await screen.findAllByRole("button", { name: "Start" });
    fireEvent.click(starts[0] as HTMLElement);

    await waitFor(() => expect(router.state.location.pathname).toBe("/prep/3"));
    expect(await screen.findByText("Latency alarm")).toBeInTheDocument();
    expect(requests).toContain("POST /api/prep/attempts");
  });
});

describe("prep runner", () => {
  it("moves forward only, autosaves, and submits the displayed rank order", async () => {
    server.use(
      http.post("/api/prep/attempts/:id/submit", async ({ request }) => {
        submitted = await request.json();
        return HttpResponse.json({ attempt: completed });
      }),
    );
    renderAt("/prep/3");

    const next = await screen.findByRole("button", { name: "Next" });
    expect(next).toBeDisabled();
    expect(screen.queryByText(/Key:/)).not.toBeInTheDocument();

    fireEvent.click(screen.getByRole("radio", { name: "Solar flares" }));
    fireEvent.click(next);

    expect(await screen.findByText("Planning")).toBeInTheDocument();
    expect(screen.queryByText("Latency alarm")).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /back|previous/i })).not.toBeInTheDocument();
    await waitFor(() => expect(requests).toContain("PATCH /api/prep/attempts/3"));

    fireEvent.click(screen.getByRole("button", { name: "Submit and score" }));

    expect(await screen.findByText("Likely screened out")).toBeInTheDocument();
    expect(submitted).toEqual({
      attempt: { responses: { "sim-001": "b", "sim-002": ["a", "b"] } },
    });
  });
});

describe("prep review", () => {
  it("shows the verdict, flags, coaching and the per-item reasoning", async () => {
    server.use(
      http.get("/api/prep/attempts/:id", () => HttpResponse.json({ attempt: completed })),
      http.get("/api/prep/attempts/:id/report", () => HttpResponse.json({ report: "# Review" })),
    );
    const { container } = renderAt("/prep/3");

    expect(await screen.findByText("62.5%")).toBeInTheDocument();
    expect(screen.getByText("Put the most urgent task at position 2.")).toBeInTheDocument();
    expect(screen.getByText(/Read the exhibit before choosing/)).toBeInTheDocument();

    const review = container.querySelector(".prep-review-items") as HTMLElement;
    expect(within(review).getByText("Key: Best answer")).toBeInTheDocument();
    expect(within(review).getByText("You: Your choice")).toBeInTheDocument();
    expect(within(review).getByText("Read the exhibit first.")).toBeInTheDocument();
    expect(
      await screen.findByRole("button", { name: "Copy review as Markdown" }),
    ).toBeInTheDocument();
  });
});
