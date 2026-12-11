/**
 * Supplies the Python test runner to the repository-task screens. The default boots the
 * Pyodide worker; tests provide a fake (jsdom has no Worker, and a real run takes seconds).
 */
import { createContext, useContext, useEffect, useState } from "react";

import { createWorkerRunner, type PythonRunner } from "./runner";

export const PythonRunnerContext = createContext<() => PythonRunner>(() => createWorkerRunner());

/** One runner per mounted screen, warmed on mount and terminated on unmount. */
export function usePythonRunner(): PythonRunner {
  const factory = useContext(PythonRunnerContext);
  const [runner] = useState(factory);
  useEffect(() => {
    runner.warm();
    return () => runner.dispose();
  }, [runner]);
  return runner;
}
