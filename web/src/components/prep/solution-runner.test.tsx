import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";

import type { PythonRunner, ScriptCase, ScriptRun } from "../../lib/pyodide/runner";
import { scratchKey } from "../../lib/python-format";
import { SolutionRunner } from "./solution-runner";

const SOLUTION = "class Solution:\n    def has(self, n):\n        return len(set(n)) != len(n)\n";

let sentCases: string[][] = [];

function fakeRunner(answer: () => Promise<ScriptRun>, seen: string[]): () => PythonRunner {
  const runner: PythonRunner = {
    warm: () => undefined,
    dispose: () => undefined,
    run: () => Promise.reject(new Error("the checklist never runs pytest")),
    exec: (code, cases = []) => {
      seen.push(code);
      sentCases.push(cases);
      return answer();
    },
  };
  return () => runner;
}

const ok = (output: string, cases: ScriptCase[] = []): ScriptRun => ({
  ok: true,
  output,
  error: "",
  duration_ms: 7,
  cases,
});

describe("SolutionRunner", () => {
  beforeEach(() => {
    localStorage.clear();
    sentCases = [];
  });

  it("sends each line as its own check and reports the tally", async () => {
    const seen: string[] = [];
    const cases = [
      { source: "Solution().has([1, 2, 1]) == True", outcome: "passed", detail: "", output: "", ms: 0.031 },
      { source: "Solution().has([1, 2, 3]) == True", outcome: "failed", detail: "False", output: "", ms: 1.5 },
    ];
    const make = fakeRunner(() => Promise.resolve(ok("", cases)), seen);
    render(<SolutionRunner slug="contains-duplicate" solution={SOLUTION} makeRunner={make} />);

    fireEvent.change(screen.getByLabelText("Run it"), {
      target: { value: "Solution().has([1, 2, 1]) == True\n\nSolution().has([1, 2, 3]) == True" },
    });
    fireEvent.click(screen.getByRole("button", { name: "Run" }));

    await waitFor(() => expect(screen.getByText("1/2 checks passed in 7 ms")).toBeInTheDocument());
    expect(screen.getByText("Pass")).toBeInTheDocument();
    expect(screen.getByText("Fail")).toBeInTheDocument();
    // Per-case runtime, at a precision that does not round every case to the same number.
    expect(screen.getByText("0.031 ms")).toBeInTheDocument();
    expect(screen.getByText("1.5 ms")).toBeInTheDocument();
    // The solution is executed on its own; the pad is checks, not appended source.
    expect(seen).toEqual([SOLUTION]);
    expect(sentCases).toEqual([
      ["Solution().has([1, 2, 1]) == True", "Solution().has([1, 2, 3]) == True"],
    ]);
  });

  it("says a run with no checks only proved it compiles", async () => {
    const make = fakeRunner(() => Promise.resolve(ok("")), []);
    render(<SolutionRunner slug="two-sum" solution={SOLUTION} makeRunner={make} />);
    fireEvent.click(screen.getByRole("button", { name: "Run" }));

    await waitFor(() =>
      expect(screen.getByText("Ran in 7 ms — add a check above to test it")).toBeInTheDocument(),
    );
  });

  it("does not count a bare call as a check it could have passed", async () => {
    const make = fakeRunner(
      () =>
        Promise.resolve(
          ok("", [
            { source: "print(Solution().has([1]))", outcome: "value", detail: "None", output: "False\n", ms: 0.01 },
            { source: "Solution().has([1, 1]) == True", outcome: "passed", detail: "", output: "", ms: 0.02 },
          ]),
        ),
      [],
    );
    render(<SolutionRunner slug="two-sum" solution={SOLUTION} makeRunner={make} />);
    fireEvent.click(screen.getByRole("button", { name: "Run" }));

    await waitFor(() => expect(screen.getByText("1/1 checks passed in 7 ms")).toBeInTheDocument());
    expect(screen.getByText("False")).toBeInTheDocument();
  });

  it("shows a traceback as the code's failure, not the app's", async () => {
    const seen: string[] = [];
    const make = fakeRunner(
      () =>
        Promise.resolve({
          ok: false,
          output: "",
          error: 'File "solution.py", line 2\nSyntaxError: invalid syntax',
          duration_ms: 0,
          cases: [],
        }),
      seen,
    );
    render(<SolutionRunner slug="two-sum" solution={SOLUTION} makeRunner={make} />);
    fireEvent.click(screen.getByRole("button", { name: "Run" }));

    await waitFor(() => expect(screen.getByText("Your code raised an error")).toBeInTheDocument());
    expect(screen.getByText(/SyntaxError: invalid syntax/)).toBeInTheDocument();
    // A failing snippet is a result, not an app error: nothing claims the page broke.
    expect(screen.queryByRole("alert")).toBeNull();
  });

  it("reports a runner that could not start as an app-level error", async () => {
    const make = fakeRunner(() => Promise.reject(new Error("Could not load Python: offline")), []);
    render(<SolutionRunner slug="two-sum" solution={SOLUTION} makeRunner={make} />);
    fireEvent.click(screen.getByRole("button", { name: "Run" }));

    expect(await screen.findByRole("alert")).toHaveTextContent("Could not load Python: offline");
  });

  it("never runs on mount, and cannot run with no solution written", () => {
    const seen: string[] = [];
    const make = fakeRunner(() => Promise.resolve(ok("")), seen);
    render(<SolutionRunner slug="two-sum" solution="   " makeRunner={make} />);

    expect(seen).toEqual([]);
    expect(screen.getByRole("button", { name: "Run" })).toBeDisabled();
  });

  it("keeps the scratch pad per problem, and survives storage being blocked", async () => {
    const seen: string[] = [];
    const make = fakeRunner(() => Promise.resolve(ok("")), seen);
    const view = render(
      <SolutionRunner slug="two-sum" solution={SOLUTION} makeRunner={make} />,
    );
    fireEvent.change(screen.getByLabelText("Run it"), { target: { value: "print('a')" } });
    await waitFor(() =>
      expect(localStorage.getItem(scratchKey("two-sum"))).toBe("print('a')"),
    );

    view.unmount();
    render(<SolutionRunner slug="two-sum" solution={SOLUTION} makeRunner={make} />);
    expect(screen.getByLabelText("Run it")).toHaveValue("print('a')");

    // A browser with site data blocked throws from the property getter itself.
    const blocked = vi.spyOn(globalThis, "localStorage", "get").mockImplementation(() => {
      throw new Error("blocked");
    });
    view.unmount();
    expect(() =>
      render(<SolutionRunner slug="three-sum" solution={SOLUTION} makeRunner={make} />),
    ).not.toThrow();
    blocked.mockRestore();
  });

  // A runner that never answers: these cases are about what the pad holds before any run.
  const idle = () => fakeRunner(() => new Promise<ScriptRun>(() => {}), []);

  it("arrives with the problem's own checks already in the pad, ready to run", () => {
    render(
      <SolutionRunner
        slug="contains-duplicate"
        solution={"class Solution:\n    def hasDuplicate(self, nums):\n        return False\n"}
        checks={["Solution().hasDuplicate([1, 1]) == True", "Solution().hasDuplicate([]) == False"]}
        makeRunner={idle()}
      />,
    );

    expect(screen.getByRole("textbox")).toHaveValue(
      "Solution().hasDuplicate([1, 1]) == True\nSolution().hasDuplicate([]) == False\n",
    );
  });

  it("renames the seeded call to the method the owner actually wrote", () => {
    render(
      <SolutionRunner
        slug="contains-duplicate"
        solution={"class Solution:\n    def containsDuplicate(self, nums):\n        return False\n"}
        checks={["Solution().hasDuplicate([1, 1]) == True"]}
        makeRunner={idle()}
      />,
    );

    expect(screen.getByRole("textbox")).toHaveValue(
      "Solution().containsDuplicate([1, 1]) == True\n",
    );
  });

  it("keeps what the owner typed over the defaults", () => {
    window.localStorage.setItem(scratchKey("contains-duplicate"), "mine()\n");
    render(
      <SolutionRunner
        slug="contains-duplicate"
        solution={SOLUTION}
        checks={["Solution().hasDuplicate([1, 1]) == True"]}
        makeRunner={idle()}
      />,
    );

    expect(screen.getByRole("textbox")).toHaveValue("mine()\n");
  });

  // Before defaults existed the pad persisted from an effect that also ran on mount, so every
  // problem the owner had opened holds "". Those must not outrank the checks.
  it("seeds over a blank saved pad, which is what the old build left behind", () => {
    window.localStorage.setItem(scratchKey("contains-duplicate"), "");
    render(
      <SolutionRunner
        slug="contains-duplicate"
        solution={"class Solution:\n    def hasDuplicate(self, nums):\n        return False\n"}
        checks={["Solution().hasDuplicate([1, 1]) == True"]}
        makeRunner={idle()}
      />,
    );

    expect(screen.getByRole("textbox")).toHaveValue("Solution().hasDuplicate([1, 1]) == True\n");
  });

  it("writes nothing until the owner edits, so an untouched visit leaves no blank behind", () => {
    render(
      <SolutionRunner
        slug="two-sum"
        solution={SOLUTION}
        checks={["Solution().twoSum([2, 7], 9) == [0, 1]"]}
        makeRunner={idle()}
      />,
    );

    expect(window.localStorage.getItem(scratchKey("two-sum"))).toBeNull();

    fireEvent.change(screen.getByRole("textbox"), { target: { value: "mine()" } });

    expect(window.localStorage.getItem(scratchKey("two-sum"))).toBe("mine()");
  });
});
