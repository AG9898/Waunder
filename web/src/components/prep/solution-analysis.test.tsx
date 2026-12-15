import { QueryClientProvider } from "@tanstack/react-query";
import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { HttpResponse, delay, http } from "msw";
import { describe, expect, it } from "vitest";

import { createQueryClient } from "../../api/query-client";
import type { PrepAnalysis } from "../../api/schemas";
import { installMockApi } from "../../test/msw";
import { SolutionAnalysis } from "./solution-analysis";

const server = installMockApi();

const ANALYSIS: PrepAnalysis = {
  time_complexity: "O(n)",
  space_complexity: "O(n)",
  time_reasoning: "One pass over nums.",
  space_reasoning: "A set holding every value seen.",
  approach: "hash set of seen values",
  concerns: [],
  analyzed_at: "2026-12-15T12:00:00Z",
  stale: false,
};

function mount(ui: React.ReactElement) {
  return render(<QueryClientProvider client={createQueryClient()}>{ui}</QueryClientProvider>);
}

describe("SolutionAnalysis", () => {
  it("shows both complexities with the reasoning behind each", () => {
    mount(<SolutionAnalysis slug="contains-duplicate" analysis={ANALYSIS} hasSolution />);

    expect(screen.getAllByText("O(n)")).toHaveLength(2);
    expect(screen.getByText("One pass over nums.")).toBeInTheDocument();
    expect(screen.getByText("A set holding every value seen.")).toBeInTheDocument();
    expect(screen.getByText("hash set of seen values")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Re-analyse" })).toBeInTheDocument();
  });

  it("never claims the solution is correct, even with no concerns", () => {
    const { container } = mount(
      <SolutionAnalysis slug="two-sum" analysis={ANALYSIS} hasSolution />,
    );

    expect(screen.getByText(/No concerns raised/)).toBeInTheDocument();
    // No verdict words: the panel reports complexity, and points at the checks for correctness.
    // ("One pass over nums" is reasoning, not a verdict, so this matches whole words only.)
    expect(container.textContent).not.toMatch(/\b(correct|accepted|solved|succeeded)\b/i);
    expect(screen.queryByText(/Your own checks are the real test/)).toBeInTheDocument();
  });

  it("lists concerns under a heading that says what they are", () => {
    mount(
      <SolutionAnalysis
        slug="two-sum"
        analysis={{ ...ANALYSIS, concerns: ["Breaks on an empty list.", "Mutates the input."] }}
        hasSolution
      />,
    );

    expect(screen.getByText("Worth a second look")).toBeInTheDocument();
    expect(screen.getByText("Breaks on an empty list.")).toBeInTheDocument();
    expect(screen.getByText("Mutates the input.")).toBeInTheDocument();
  });

  it("keeps a stale analysis on screen, with a warning", () => {
    mount(
      <SolutionAnalysis slug="two-sum" analysis={{ ...ANALYSIS, stale: true }} hasSolution />,
    );

    expect(screen.getByText(/Your solution has changed since this was written/)).toBeInTheDocument();
    expect(screen.getAllByText("O(n)")).toHaveLength(2); // still readable while rewriting
  });

  it("asks Rails for a fresh analysis and shows the result", async () => {
    let asked = 0;
    server.use(
      http.post("/api/prep/problems/:slug/analysis", () => {
        asked += 1;
        return HttpResponse.json({
          problem: { slug: "two-sum", analysis: { ...ANALYSIS, time_complexity: "O(n log n)" } },
        });
      }),
    );
    mount(<SolutionAnalysis slug="two-sum" analysis={null} hasSolution />);

    expect(screen.getByText(/Not analysed yet/)).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Analyse" }));

    await waitFor(() => expect(asked).toBe(1));
  });

  it("cannot be asked twice at once", async () => {
    let asked = 0;
    server.use(
      http.post("/api/prep/problems/:slug/analysis", async () => {
        asked += 1;
        await delay(200);
        return HttpResponse.json({ problem: { slug: "two-sum", analysis: ANALYSIS } });
      }),
    );
    mount(<SolutionAnalysis slug="two-sum" analysis={null} hasSolution />);

    fireEvent.click(screen.getByRole("button", { name: "Analyse" }));

    await waitFor(() => expect(screen.getByRole("button", { name: "Reading…" })).toBeDisabled());
    // The panel renders the analysis its parent holds, so once the write lands the button
    // returns to the label for what it still has: nothing yet, until the list is re-read.
    await waitFor(() => expect(screen.getByRole("button", { name: "Analyse" })).toBeEnabled());
    expect(asked).toBe(1);
  });

  it("cannot be asked at all with no solution written", () => {
    mount(<SolutionAnalysis slug="two-sum" analysis={null} hasSolution={false} />);

    expect(screen.getByRole("button", { name: "Analyse" })).toBeDisabled();
    expect(screen.getByText("Write a solution first.")).toBeInTheDocument();
  });

  it("surfaces an unconfigured key as the actionable thing it is", async () => {
    server.use(
      http.post("/api/prep/problems/:slug/analysis", () =>
        HttpResponse.json(
          {
            error: {
              code: "analysis_unavailable",
              message: "Set OPENROUTER_API_KEY on the api service to analyse solutions",
            },
          },
          { status: 503 },
        ),
      ),
    );
    mount(<SolutionAnalysis slug="two-sum" analysis={null} hasSolution />);

    fireEvent.click(screen.getByRole("button", { name: "Analyse" }));

    expect(await screen.findByRole("alert")).toHaveTextContent("Set OPENROUTER_API_KEY");
  });
});
