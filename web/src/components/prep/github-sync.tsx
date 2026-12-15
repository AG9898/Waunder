/**
 * The GitHub controls for the coding-practice checklist.
 *
 * Push sends the solutions saved in Rails to `waunder/<category>/<slug>.py` in the owner's
 * solutions repository; Import reads the submissions NeetCode's own sync wrote there and fills
 * in problems that have no solution here yet. Rails owns both decisions — this only asks and
 * reports. Nothing retries by itself: a failed sync waits for another press.
 *
 * Push is held while an edit is still on its way to Rails, because Rails pushes what it has
 * stored, not what is on screen; pushing a second earlier would publish the previous version.
 */
import { useMutation, useQueryClient } from "@tanstack/react-query";
import { useState } from "react";

import { syncPrepProblems } from "../../api/endpoints";
import { apiErrorMessage } from "../../api/errors";
import { queryKeys } from "../../api/keys";
import { summarizeSync } from "../../lib/prep-problems";

export function GithubSync({
  slug,
  allowImport = false,
  blockedReason = "",
}: {
  /** Push only this problem. Omit to push every problem that has a solution. */
  slug?: string;
  /** Offer the import direction too (the checklist, not one problem's screen). */
  allowImport?: boolean;
  /** Non-empty while pushing would publish a stale copy; the button says so. */
  blockedReason?: string;
}) {
  const queryClient = useQueryClient();
  const [message, setMessage] = useState("");

  const sync = useMutation({
    mutationFn: (direction: "push" | "pull") => syncPrepProblems({ direction, slug }),
    onSuccess: async (result) => {
      setMessage(summarizeSync(result));
      // An import writes solutions and statuses, so the checklist has to be re-read.
      if (result.direction === "pull") {
        await queryClient.invalidateQueries({ queryKey: queryKeys.prep.problems() });
      }
    },
    onError: () => setMessage(""),
  });

  const busy = sync.isPending;
  const held = blockedReason !== "";

  return (
    <div className="prep-github">
      <div className="prep-github-actions">
        <button
          type="button"
          disabled={busy || held}
          title={held ? blockedReason : undefined}
          onClick={() => sync.mutate("push")}
        >
          {busy && sync.variables === "push"
            ? "Pushing…"
            : slug === undefined
              ? "Push all to GitHub"
              : "Push to GitHub"}
        </button>
        {allowImport ? (
          <button type="button" disabled={busy} onClick={() => sync.mutate("pull")}>
            {busy && sync.variables === "pull" ? "Importing…" : "Import from NeetCode"}
          </button>
        ) : null}
      </div>
      {held ? <p className="prep-github-note">{blockedReason}</p> : null}
      {sync.isError ? (
        <p className="prep-error" role="alert">
          {apiErrorMessage(sync.error) || "Could not reach GitHub."}
        </p>
      ) : message !== "" ? (
        <p className="prep-github-note" aria-live="polite">
          {message}
        </p>
      ) : null}
    </div>
  );
}
