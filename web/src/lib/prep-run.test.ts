import { describe, expect, it } from "vitest";

import type { ScriptCase } from "./pyodide/runner";
import { caseTally, formatMs } from "./prep-run";

const makeCase = (outcome: string): ScriptCase => ({
  source: "x",
  outcome,
  detail: "",
  output: "",
  ms: 0,
});

describe("formatMs", () => {
  it("keeps enough precision that fast cases stay distinguishable", () => {
    expect(formatMs(0.031)).toBe("0.031 ms");
    expect(formatMs(0)).toBe("0.000 ms");
    expect(formatMs(1.5)).toBe("1.5 ms");
    expect(formatMs(12.34)).toBe("12.3 ms");
    expect(formatMs(1234.6)).toBe("1235 ms");
  });
});

describe("caseTally", () => {
  it("counts only the checks that claimed something", () => {
    expect(
      caseTally([
        makeCase("passed"),
        makeCase("failed"),
        makeCase("error"),
        makeCase("value"), // a bare print(…): not a claim either way
      ]),
    ).toEqual({ checks: 3, passed: 1 });
  });

  it("reports no checks when nothing was asserted", () => {
    expect(caseTally([])).toEqual({ checks: 0, passed: 0 });
    expect(caseTally([makeCase("value")])).toEqual({ checks: 0, passed: 0 });
  });
});
