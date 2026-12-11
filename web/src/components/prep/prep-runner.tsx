/**
 * Runs an in-progress attempt one item at a time, with no going back, as the real
 * assessment does. Each "Next" autosaves the answers so far (PATCH), so a reload or a
 * different device resumes at the first unanswered item; the last item submits.
 *
 * The work simulation is timed from the server's `deadline_at`. At zero it submits whatever
 * is answered, as the real timer would. Rails also marks a late submit as overtime and drops
 * the verdict a band, so a stalled tab can't buy time. Nothing is retried automatically: a
 * failed save or submit is shown and waits for the owner.
 */
import { useMutation, useQueryClient } from "@tanstack/react-query";
import { useEffect, useRef, useState } from "react";

import { savePrepResponses, submitPrepAttempt } from "../../api/endpoints";
import { apiErrorMessage } from "../../api/errors";
import { queryKeys } from "../../api/keys";
import type { PrepAttempt } from "../../api/schemas";
import {
  formatClock,
  isAnswered,
  rankValue,
  resumeIndex,
  secondsSince,
  secondsUntil,
} from "../../lib/prep";
import type { PrepResponses } from "../../lib/prep";
import { SimulationItem, StyleItem } from "./prep-items";

export function PrepRunner({ attempt }: { attempt: PrepAttempt }) {
  const queryClient = useQueryClient();
  const [responses, setResponses] = useState<PrepResponses>(() => ({ ...attempt.responses }));
  const [index, setIndex] = useState(() => resumeIndex(attempt.items, attempt.responses));
  const [now, setNow] = useState(() => Date.now());
  const responsesRef = useRef(responses);
  const autoSubmitted = useRef(false);

  const save = useMutation({
    mutationFn: (next: PrepResponses) => savePrepResponses(attempt.id, next),
  });
  const submit = useMutation({
    mutationFn: (next: PrepResponses) => submitPrepAttempt(attempt.id, next),
    onSuccess: async (done) => {
      queryClient.setQueryData(queryKeys.prep.attempt(attempt.id), done);
      await queryClient.invalidateQueries({ queryKey: queryKeys.prep.overview() });
      window.scrollTo({ top: 0 });
    },
  });
  const submitRef = useRef(submit.mutate);

  useEffect(() => {
    responsesRef.current = responses;
    submitRef.current = submit.mutate;
  });

  const timed = attempt.deadline_at !== null;
  useEffect(() => {
    const id = window.setInterval(() => {
      const at = Date.now();
      setNow(at);
      const left = secondsUntil(attempt.deadline_at, at);
      if (left !== null && left <= 0 && !autoSubmitted.current) {
        autoSubmitted.current = true;
        submitRef.current(responsesRef.current);
      }
    }, 1000);
    return () => window.clearInterval(id);
  }, [attempt.deadline_at]);

  const item = attempt.items[index];
  if (item === undefined) return <p className="prep-error">This attempt has no items.</p>;

  const value = responses[item.id];
  const answered = isAnswered(item, value);
  const last = index === attempt.items.length - 1;
  const left = secondsUntil(attempt.deadline_at, now);
  const previous = attempt.items[index - 1];
  const newSection =
    attempt.kind === "work_style" && (previous === undefined || previous.section !== item.section);

  function setValue(next: unknown) {
    if (item === undefined) return;
    setResponses((current) => ({ ...current, [item.id]: next }));
  }

  function advance() {
    if (item === undefined || !answered) return;
    // A rank item's displayed order is its answer until the owner moves something.
    const next =
      item.type === "rank" && responses[item.id] === undefined
        ? { ...responses, [item.id]: rankValue(item, undefined) }
        : responses;
    setResponses(next);
    if (last) {
      autoSubmitted.current = true;
      submit.mutate(next);
      return;
    }
    save.mutate(next);
    setIndex(index + 1);
    window.scrollTo({ top: 0 });
  }

  return (
    <div className="prep-runner">
      <div className="prep-runner-bar">
        <span className="prep-progress">
          {index + 1} / {attempt.items.length}
        </span>
        <span className="prep-progress-track" aria-hidden="true">
          <span style={{ width: `${((index + 1) / attempt.items.length) * 100}%` }} />
        </span>
        {timed && left !== null ? (
          <span className={left <= 300 ? "prep-clock is-low" : "prep-clock"} role="timer">
            {formatClock(left)} left
          </span>
        ) : (
          <span className="prep-clock">{formatClock(secondsSince(attempt.started_at, now))}</span>
        )}
      </div>

      {index === 0 && attempt.intro ? <p className="prep-intro">{attempt.intro}</p> : null}
      {newSection ? (
        <div className="prep-section-head">
          <h2>{item.section_title}</h2>
          <p>{item.section_intro}</p>
        </div>
      ) : null}

      {attempt.kind === "work_simulation" ? (
        <SimulationItem key={item.id} item={item} value={value} onChange={setValue} />
      ) : (
        <StyleItem key={item.id} item={item} value={value} onChange={setValue} />
      )}

      <div className="prep-runner-actions">
        <button
          className="prep-next"
          type="button"
          disabled={!answered || submit.isPending}
          onClick={advance}
        >
          {last ? (submit.isPending ? "Scoring…" : "Submit and score") : "Next"}
        </button>
        <span className="prep-no-back">No going back once you move on.</span>
      </div>
      {save.isError ? (
        <p className="prep-error" role="alert">
          Progress was not saved ({apiErrorMessage(save.error) || "network error"}). Your answers
          are still on this screen, and the next step or the submit will send them again.
        </p>
      ) : null}
      {submit.isError ? (
        <p className="prep-error" role="alert">
          Could not submit ({apiErrorMessage(submit.error) || "network error"}). Press submit again
          when you're back online.
        </p>
      ) : null}
    </div>
  );
}
