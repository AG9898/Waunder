import { QueryClientProvider } from "@tanstack/react-query";
import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { HttpResponse, delay, http } from "msw";
import { beforeEach, describe, expect, it } from "vitest";

import { createQueryClient } from "../../api/query-client";
import { summarizeSync } from "../../lib/prep-problems";
import { installMockApi } from "../../test/msw";
import { GithubSync } from "./github-sync";

const server = installMockApi();

let sent: { direction: string; slug?: string }[] = [];

function mount(ui: React.ReactElement) {
  return render(<QueryClientProvider client={createQueryClient()}>{ui}</QueryClientProvider>);
}

function okSync(direction: string, counts: Record<string, number>) {
  return http.post("/api/prep/problems/sync", async ({ request }) => {
    const body = (await request.json()) as { sync: { direction: string; slug?: string } };
    sent.push(body.sync);
    return HttpResponse.json({
      direction,
      repo: "AG9898/neetcode-submissions",
      counts,
      problems: [],
    });
  });
}

describe("GithubSync", () => {
  beforeEach(() => {
    sent = [];
  });

  it("pushes one problem and reports what the repository did", async () => {
    server.use(okSync("push", { created: 1, unchanged: 2 }));
    mount(<GithubSync slug="two-sum" />);

    fireEvent.click(screen.getByRole("button", { name: "Push to GitHub" }));

    await waitFor(() =>
      expect(
        screen.getByText("AG9898/neetcode-submissions: 1 added, 2 already up to date."),
      ).toBeInTheDocument(),
    );
    expect(sent).toEqual([{ direction: "push", slug: "two-sum" }]);
  });

  it("pushes every problem when no slug is given, and offers no import there", () => {
    mount(<GithubSync slug="two-sum" />);
    expect(screen.queryByRole("button", { name: "Import from NeetCode" })).toBeNull();
    expect(screen.getByRole("button", { name: "Push to GitHub" })).toBeInTheDocument();
  });

  it("imports only when asked to, and sends the pull direction", async () => {
    server.use(okSync("pull", { imported: 3, kept: 1 }));
    mount(<GithubSync allowImport />);

    expect(screen.getByRole("button", { name: "Push all to GitHub" })).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Import from NeetCode" }));

    await waitFor(() => expect(screen.getByText(/3 imported/)).toBeInTheDocument());
    expect(sent).toEqual([{ direction: "pull" }]);
  });

  it("holds the push while an edit is still on its way to Rails", () => {
    mount(<GithubSync slug="two-sum" blockedReason="Waiting for your edit to be saved." />);

    expect(screen.getByRole("button", { name: "Push to GitHub" })).toBeDisabled();
    expect(screen.getByText("Waiting for your edit to be saved.")).toBeInTheDocument();
    expect(sent).toEqual([]);
  });

  it("disables both buttons while a sync is in flight, so it cannot be sent twice", async () => {
    server.use(
      http.post("/api/prep/problems/sync", async ({ request }) => {
        sent.push((await request.json() as { sync: { direction: string } }).sync);
        await delay(200);
        return HttpResponse.json({ direction: "push", repo: "r", counts: {}, problems: [] });
      }),
    );
    mount(<GithubSync allowImport />);

    fireEvent.click(screen.getByRole("button", { name: "Push all to GitHub" }));

    await waitFor(() => expect(screen.getByRole("button", { name: "Pushing…" })).toBeDisabled());
    expect(screen.getByRole("button", { name: "Import from NeetCode" })).toBeDisabled();
    await waitFor(() => expect(screen.getByText(/Nothing to push yet/)).toBeInTheDocument());
    expect(sent).toHaveLength(1);
  });

  it("shows an unconfigured token as the actionable thing it is, and never retries", async () => {
    let calls = 0;
    server.use(
      http.post("/api/prep/problems/sync", () => {
        calls += 1;
        return HttpResponse.json(
          {
            error: {
              code: "github_not_configured",
              message: "Set GITHUB_TOKEN on the api service to push solutions to GitHub",
            },
          },
          { status: 503 },
        );
      }),
    );
    mount(<GithubSync slug="two-sum" />);

    fireEvent.click(screen.getByRole("button", { name: "Push to GitHub" }));

    expect(await screen.findByRole("alert")).toHaveTextContent("Set GITHUB_TOKEN");
    await delay(100);
    expect(calls).toBe(1);
  });
});

describe("summarizeSync", () => {
  it("says plainly when there was nothing to do, per direction", () => {
    const base = { repo: "r", problems: [] };
    expect(summarizeSync({ ...base, direction: "push", counts: {} })).toMatch(/Nothing to push/);
    expect(summarizeSync({ ...base, direction: "pull", counts: {} })).toMatch(/No submissions/);
    expect(summarizeSync({ ...base, direction: "push", counts: { created: 0 } })).toMatch(
      /Nothing to push/,
    );
  });

  it("passes an action it does not know through rather than dropping it", () => {
    expect(
      summarizeSync({ repo: "r", problems: [], direction: "push", counts: { quarantined: 2 } }),
    ).toBe("r: 2 quarantined.");
  });
});
