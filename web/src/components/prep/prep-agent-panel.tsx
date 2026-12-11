/** "Review with an agent": the attempt's stored review as Markdown, plus the CLI to fetch it. */
import { useQuery } from "@tanstack/react-query";

import { fetchPrepReport } from "../../api/endpoints";
import { queryKeys } from "../../api/keys";
import { CopyButton } from "../copy-button";

export function PrepAgentPanel({
  attemptId,
  version = "",
}: {
  attemptId: number;
  version?: string;
}) {
  const report = useQuery({
    // `version` changes when the stored review changes (a written review arriving), so the
    // Markdown is re-read rather than served stale from the cache.
    queryKey: [...queryKeys.prep.attempt(attemptId), "report", version],
    queryFn: ({ signal }) => fetchPrepReport(attemptId, { signal }),
  });

  return (
    <section className="prep-panel prep-agent">
      <h2>Review with an agent</h2>
      <p>
        Copy the full review as Markdown to paste into a session, or ask an agent to run{" "}
        <code>bin/prep-report {attemptId}</code> against the api service. Every attempt is stored.
      </p>
      {report.data !== undefined ? (
        <CopyButton text={report.data} label="Copy review as Markdown" />
      ) : (
        <p className="prep-meta">
          {report.isError ? "Could not load the report." : "Preparing report…"}
        </p>
      )}
    </section>
  );
}
