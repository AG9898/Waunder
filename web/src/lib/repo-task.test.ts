import { describe, expect, it } from "vitest";

import {
  diffLineKind,
  firstSourceFile,
  gradingFailure,
  sortFilePaths,
  splitFences,
  splitNodeId,
  summarizeRun,
} from "./repo-task";

describe("repo-task helpers", () => {
  it("orders README, sources, then tests and opens the first source file", () => {
    const paths = ["tests/test_a.py", "shop/z.py", "README.md", "shop/a.py", "tests/conftest.py"];
    expect(sortFilePaths(paths)).toEqual([
      "README.md",
      "shop/a.py",
      "shop/z.py",
      "tests/conftest.py",
      "tests/test_a.py",
    ]);
    expect(firstSourceFile(paths)).toBe("shop/a.py");
    expect(firstSourceFile([])).toBe("");
  });

  it("summarizes a run and splits node ids", () => {
    expect(
      summarizeRun({
        tests: [
          { nodeid: "a", outcome: "passed", message: "" },
          { nodeid: "b", outcome: "failed", message: "" },
        ],
      }),
    ).toEqual({ passed: 1, failed: 1, total: 2 });
    expect(splitNodeId("tests/test_a.py::test_x[1-2]")).toEqual({
      name: "test_x[1-2]",
      where: "tests/test_a.py",
    });
    expect(splitNodeId("tests/test_a.py")).toEqual({ name: "tests/test_a.py", where: "" });
  });

  it("grades a timed-out run but not a failure to load Python", () => {
    expect(gradingFailure(new Error("The tests ran for more than 30s")).gradable).toBe(true);
    expect(gradingFailure(new Error("Could not load Python: offline")).gradable).toBe(false);
  });

  it("splits fenced code out of assistant Markdown", () => {
    expect(splitFences("Try this:\n```python\nx = 1\n```\nThen run it.")).toEqual([
      { kind: "text", text: "Try this:" },
      { kind: "code", lang: "python", text: "x = 1" },
      { kind: "text", text: "Then run it." },
    ]);
    expect(splitFences("```\nunterminated")).toEqual([
      { kind: "code", lang: "", text: "unterminated" },
    ]);
  });

  it("classifies diff lines", () => {
    expect(["@@ -1 +1 @@", "+a", "-b", " c"].map(diffLineKind)).toEqual([
      "hunk",
      "add",
      "del",
      "ctx",
    ]);
  });
});
