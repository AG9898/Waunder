/**
 * Module worker that runs the practice repository's pytest suite in Pyodide, so the code the
 * owner writes never runs on the main thread (an infinite loop only costs this worker, which
 * the runner terminates) and never runs on a server. Pyodide (~10 MB) comes from its CDN on the
 * first run and is then served from the browser's HTTP cache.
 *
 * Protocol: `{type: "init"}` → `{type: "ready"}` | `{type: "error"}`;
 * `{type: "run", id, files, hidden, target}` → `{type: "result", id, run}` | `{type: "error", id}`;
 * `{type: "exec", id, code, cases}` → `{type: "exec_result", id, run}` | `{type: "error", id}` —
 * one standalone snippet plus a list of check expressions, for the checklist's Run button,
 * with no workspace and no pytest.
 */
import type { PyodideInterface } from "pyodide";

import harness from "./harness.py?raw";
import { PYODIDE_INDEX_URL } from "./version";

interface WorkerScope {
  onmessage: ((event: MessageEvent<WorkerRequest>) => void) | null;
  postMessage(message: WorkerResponse): void;
}

type WorkerRequest =
  | { type: "init" }
  | {
      type: "run";
      id: number;
      files: Record<string, string>;
      hidden: Record<string, string>;
      target: "visible" | "hidden";
    }
  | { type: "exec"; id: number; code: string; cases: string[] };

type WorkerResponse =
  | { type: "ready" }
  | { type: "result"; id: number; run: string }
  | { type: "exec_result"; id: number; run: string }
  | { type: "error"; id?: number; message: string };

const scope = self as unknown as WorkerScope;
let pyodide: Promise<PyodideInterface> | null = null;

function boot(): Promise<PyodideInterface> {
  pyodide ??= (async () => {
    const module = (await import(/* @vite-ignore */ `${PYODIDE_INDEX_URL}pyodide.mjs`)) as {
      loadPyodide: (options: { indexURL: string }) => Promise<PyodideInterface>;
    };
    const py = await module.loadPyodide({ indexURL: PYODIDE_INDEX_URL });
    await py.loadPackage("pytest");
    py.runPython(harness);
    return py;
  })();
  return pyodide;
}

function writeWorkspace(
  py: PyodideInterface,
  files: Record<string, string>,
  hidden: Record<string, string>,
) {
  py.runPython(
    'import shutil, os\nshutil.rmtree("/work", ignore_errors=True)\nos.makedirs("/work/_hidden")',
  );
  for (const [path, text] of Object.entries(files)) {
    const full = `/work/${path}`;
    py.FS.mkdirTree(full.slice(0, full.lastIndexOf("/")));
    py.FS.writeFile(full, text);
  }
  for (const [path, text] of Object.entries(hidden)) {
    py.FS.writeFile(`/work/_hidden/${path.split("/").pop() ?? path}`, text);
  }
}

scope.onmessage = (event) => {
  const request = event.data;
  void (async () => {
    try {
      const py = await boot();
      if (request.type === "init") {
        scope.postMessage({ type: "ready" });
        return;
      }
      if (request.type === "exec") {
        const run = py.runPython(
          `run_script(${JSON.stringify(request.code)}, ${JSON.stringify(request.cases)})`,
        ) as string;
        scope.postMessage({ type: "exec_result", id: request.id, run });
        return;
      }
      writeWorkspace(py, request.files, request.hidden);
      const run = py.runPython(`run_tests(${JSON.stringify(request.target)})`) as string;
      scope.postMessage({ type: "result", id: request.id, run });
    } catch (error) {
      const message = error instanceof Error ? error.message : String(error);
      scope.postMessage({
        type: "error",
        id: request.type === "init" ? undefined : request.id,
        message,
      });
    }
  })();
};
