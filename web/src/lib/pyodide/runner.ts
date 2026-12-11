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

export interface PythonRunner {
  /** Start loading Pyodide in the background. */
  warm(): void;
  run(
    files: Record<string, string>,
    target: "visible" | "hidden",
    hidden?: Record<string, string>,
  ): Promise<TestRun>;
  dispose(): void;
}

/** The run was cut short because the runner was disposed (the screen unmounted), not by the code. */
export class RunnerStoppedError extends Error {
  constructor() {
    super("The test run was stopped.");
    this.name = "RunnerStoppedError";
  }
}

type Pending = { resolve: (run: TestRun) => void; reject: (error: Error) => void };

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
        if (data.type === "result") {
          const parsed = TestRunSchema.safeParse(JSON.parse(String(data.run)));
          if (parsed.success) waiter.resolve(parsed.data);
          else waiter.reject(new Error("The test runner returned an unreadable result."));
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

  return {
    warm() {
      disposed = false;
      void start().catch(() => undefined);
    },
    async run(files, target, hidden = {}) {
      await ready_();
      const id = nextId++;
      const active = worker;
      return new Promise<TestRun>((resolve, reject) => {
        const timer = setTimeout(() => {
          if (!pending.has(id)) return;
          pending.delete(id);
          kill(new Error("The test run timed out."));
          reject(
            new Error(
              `The tests ran for more than ${Math.round(timeoutMs / 1000)}s and were stopped (an infinite loop?).`,
            ),
          );
        }, timeoutMs);
        pending.set(id, {
          resolve: (run) => {
            clearTimeout(timer);
            resolve(run);
          },
          reject: (error) => {
            clearTimeout(timer);
            reject(error);
          },
        });
        active?.postMessage({ type: "run", id, files, hidden, target });
      });
    },
    dispose() {
      disposed = true;
      kill();
    },
  };
}
