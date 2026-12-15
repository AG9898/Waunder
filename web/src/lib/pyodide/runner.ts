/**
 * Main-thread handle on the Pyodide test worker (./worker.ts). One run at a time; a run that
 * exceeds the time budget terminates the worker (the only way to stop a runaway Python loop)
 * and the next run boots a fresh one. Loading Pyodide does not count against the budget.
 *
 * Components take a `PythonRunner` so tests can substitute a fake: jsdom has no Worker.
 */
import { z } from "zod";

export const RUN_TIMEOUT_MS = 30_000;

const TestOutcomeSchema = z.object({
  nodeid: z.string(),
  outcome: z.string(),
  message: z.string().default(""),
});
const TestRunSchema = z.object({
  exit_code: z.number(),
  tests: z.array(TestOutcomeSchema),
  output: z.string().default(""),
});
export type TestOutcome = z.infer<typeof TestOutcomeSchema>;
export type TestRun = z.infer<typeof TestRunSchema>;

/** One check expression: how it was judged, what it produced and how long it took. */
const ScriptCaseSchema = z.object({
  source: z.string(),
  /** passed | failed | error | value (not a true/false claim, e.g. a bare `print(...)`). */
  outcome: z.string(),
  detail: z.string().default(""),
  output: z.string().default(""),
  ms: z.number().default(0),
});
export type ScriptCase = z.infer<typeof ScriptCaseSchema>;

/** What one standalone snippet printed, and how it failed. See harness.py `run_script`. */
const ScriptRunSchema = z.object({
  ok: z.boolean(),
  output: z.string().default(""),
  error: z.string().default(""),
  duration_ms: z.number().default(0),
  cases: z.array(ScriptCaseSchema).default([]),
});
export type ScriptRun = z.infer<typeof ScriptRunSchema>;

export interface PythonRunner {
  /** Start loading Pyodide in the background. */
  warm(): void;
  run(
    files: Record<string, string>,
    target: "visible" | "hidden",
    hidden?: Record<string, string>,
  ): Promise<TestRun>;
  /**
   * Run one standalone snippet, then evaluate each check expression against it, timed
   * separately. The checklist's Run button; never used by the repository task.
   */
  exec(code: string, cases?: string[]): Promise<ScriptRun>;
  dispose(): void;
}

/** The run was cut short because the runner was disposed (the screen unmounted), not by the code. */
export class RunnerStoppedError extends Error {
  constructor() {
    super("The test run was stopped.");
    this.name = "RunnerStoppedError";
  }
}

// A waiter carries its own parser, so the test protocol and the snippet protocol share one
// request/timeout/termination path without either knowing about the other's payload.
type Pending = { settle: (raw: string) => void; reject: (error: Error) => void };

export function createWorkerRunner(timeoutMs = RUN_TIMEOUT_MS): PythonRunner {
  let worker: Worker | null = null;
  let ready: Promise<void> | null = null;
  let abortReady: ((error: Error) => void) | null = null;
  let disposed = false;
  let nextId = 1;
  const pending = new Map<number, Pending>();

  function start(): Promise<void> {
    if (worker !== null && ready !== null) return ready;
    const fresh = new Worker(new URL("./worker.ts", import.meta.url), { type: "module" });
    worker = fresh;
    ready = new Promise<void>((resolve, reject) => {
      abortReady = reject;
      fresh.onmessage = (event: MessageEvent<Record<string, unknown>>) => {
        const data = event.data;
        if (data.type === "ready") {
          resolve();
          return;
        }
        const id = typeof data.id === "number" ? data.id : undefined;
        if (data.type === "error" && id === undefined) {
          reject(new Error(`Could not load Python: ${String(data.message)}`));
          return;
        }
        if (id === undefined) return;
        const waiter = pending.get(id);
        if (!waiter) return;
        pending.delete(id);
        if (data.type === "result" || data.type === "exec_result") {
          waiter.settle(String(data.run));
        } else {
          waiter.reject(new Error(String(data.message)));
        }
      };
      fresh.onerror = (event) => reject(new Error(event.message || "The Python worker failed."));
    });
    ready.catch((error: unknown) => {
      if (!(error instanceof RunnerStoppedError))
        kill(error instanceof Error ? error : new Error(String(error)));
    });
    fresh.postMessage({ type: "init" });
    return ready;
  }

  function kill(reason: Error = new RunnerStoppedError()) {
    worker?.terminate();
    worker = null;
    ready = null;
    abortReady?.(reason);
    abortReady = null;
    for (const waiter of pending.values()) waiter.reject(reason);
    pending.clear();
  }

  // React may dispose and re-warm the same runner (development double-mount); a run waiting
  // for Python to load then waits for the fresh worker instead of failing.
  async function ready_() {
    for (;;) {
      try {
        await start();
        return;
      } catch (error) {
        if (!(error instanceof RunnerStoppedError) || disposed) throw error;
      }
    }
  }

  // One request, one timeout. A run that outlives the budget can only be stopped by
  // terminating the worker, so the budget is also what guarantees a runaway loop ends.
  async function request<T>(
    schema: { safeParse: (value: unknown) => { success: true; data: T } | { success: false } },
    subject: string,
    build: (id: number) => Record<string, unknown>,
  ): Promise<T> {
    await ready_();
    const id = nextId++;
    const active = worker;
    return new Promise<T>((resolve, reject) => {
      const timer = setTimeout(() => {
        if (!pending.has(id)) return;
        pending.delete(id);
        kill(new Error("The run timed out."));
        reject(
          new Error(
            `${subject} ran for more than ${Math.round(timeoutMs / 1000)}s and was stopped (an infinite loop?).`,
          ),
        );
      }, timeoutMs);
      pending.set(id, {
        settle: (raw) => {
          clearTimeout(timer);
          let parsed;
          try {
            parsed = schema.safeParse(JSON.parse(raw));
          } catch {
            parsed = { success: false as const };
          }
          if (parsed.success) resolve(parsed.data);
          else reject(new Error("The Python runner returned an unreadable result."));
        },
        reject: (error) => {
          clearTimeout(timer);
          reject(error);
        },
      });
      active?.postMessage(build(id));
    });
  }

  return {
    warm() {
      disposed = false;
      void start().catch(() => undefined);
    },
    async run(files, target, hidden = {}) {
      return request(TestRunSchema, "The test run", (id) => ({
        type: "run",
        id,
        files,
        hidden,
        target,
      }));
    },
    async exec(code, cases = []) {
      return request(ScriptRunSchema, "Your code", (id) => ({ type: "exec", id, code, cases }));
    },
    dispose() {
      disposed = true;
      kill();
    },
  };
}
