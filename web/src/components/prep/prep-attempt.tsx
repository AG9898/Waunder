/**
 * `/prep/:id`: one practice attempt. While in progress it runs the items; once submitted it
 * shows the frozen review Rails returned. Both states share the `.prep` page container.
 */
import { useQuery } from "@tanstack/react-query";
import { useEffect } from "react";
import { Link, useParams } from "react-router";

import { fetchPrepAttempt } from "../../api/endpoints";
import { queryKeys } from "../../api/keys";
import { KIND_TITLES } from "../../lib/prep";
import { AppChrome } from "../app-chrome";
import { LoadError, Loading } from "../load-state";
import { PrepReview } from "./prep-review";
import { PrepRunner } from "./prep-runner";

export function PrepAttemptScreen() {
  const id = Number(useParams().id);
  // Arriving from a scrolled overview would otherwise open the attempt mid-page.
  useEffect(() => {
    window.scrollTo({ top: 0 });
  }, [id]);
  const { data, error, isPending } = useQuery({
    queryKey: queryKeys.prep.attempt(id),
    queryFn: ({ signal }) => fetchPrepAttempt(id, { signal }),
    // Refetching mid-attempt would reset nothing (the runner seeds once) but it would
    // waste a request per focus; a completed review is immutable.
    refetchOnWindowFocus: false,
  });

  return (
    <div className="prep prep-attempt">
      <AppChrome />
      <p className="prep-back">
        <Link to="/prep">← Assessment prep</Link>
      </p>
      <h1>{data ? (KIND_TITLES[data.kind] ?? data.title) : "Practice attempt"}</h1>
      {data !== undefined ? (
        data.result !== null ? (
          <PrepReview attempt={data} result={data.result} />
        ) : (
          <PrepRunner attempt={data} />
        )
      ) : isPending ? (
        <Loading />
      ) : (
        <LoadError error={error} />
      )}
    </div>
  );
}
