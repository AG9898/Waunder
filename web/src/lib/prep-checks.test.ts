import { describe, expect, it } from "vitest";

import { authoredMethod, seedChecks, solutionMethod } from "./prep-checks";

const CHECKS = [
  "Solution().hasDuplicate([1, 2, 3, 1]) == True",
  "Solution().hasDuplicate([1, 2, 3]) == False",
];

describe("solutionMethod", () => {
  it("reads the single public method the owner wrote", () => {
    expect(
      solutionMethod("class Solution:\n    def containsDuplicate(self, nums):\n        return False\n"),
    ).toBe("containsDuplicate");
  });

  it("ignores dunders and private helpers", () => {
    expect(
      solutionMethod(
        "class Solution:\n    def __init__(self):\n        pass\n    def _walk(self, n):\n        pass\n    def solve(self, n):\n        pass\n",
      ),
    ).toBe("solve");
  });

  it("gives nothing for a design problem with several methods", () => {
    expect(solutionMethod("class Trie:\n    def insert(self, w):\n        pass\n    def search(self, w):\n        pass\n")).toBe("");
  });

  it("gives nothing for an empty solution", () => {
    expect(solutionMethod("")).toBe("");
  });
});

describe("authoredMethod", () => {
  it("reads the method the checks agree on", () => {
    expect(authoredMethod(CHECKS)).toBe("hasDuplicate");
  });

  it("gives nothing when the checks construct their own class", () => {
    expect(authoredMethod(["t = Trie()", "t.insert('a') is None"])).toBe("");
  });
});

describe("seedChecks", () => {
  it("renames the call to the method the owner actually wrote", () => {
    const seeded = seedChecks(
      CHECKS,
      "class Solution:\n    def containsDuplicate(self, nums):\n        return len(set(nums)) < len(nums)\n",
    );

    expect(seeded).toBe(
      "Solution().containsDuplicate([1, 2, 3, 1]) == True\nSolution().containsDuplicate([1, 2, 3]) == False\n",
    );
  });

  it("leaves the authored name alone when it already matches", () => {
    expect(seedChecks(CHECKS, "class Solution:\n    def hasDuplicate(self, nums):\n        pass\n")).toBe(
      `${CHECKS.join("\n")}\n`,
    );
  });

  it("leaves the authored name alone when there is no solution to read", () => {
    expect(seedChecks(CHECKS, "")).toBe(`${CHECKS.join("\n")}\n`);
  });

  it("does not touch a check that builds its own class", () => {
    const design = ["codec = Codec()", "codec.deserialize(codec.serialize(None)) is None"];

    expect(seedChecks(design, "class Codec:\n    def serialize(self, root):\n        pass\n")).toBe(
      `${design.join("\n")}\n`,
    );
  });

  it("renames only the call, never a string or a similarly named symbol", () => {
    const seeded = seedChecks(
      ["Solution().encode(['hasDuplicate']) == 'x'"],
      "class Solution:\n    def encodeList(self, xs):\n        pass\n",
    );

    expect(seeded).toBe("Solution().encodeList(['hasDuplicate']) == 'x'\n");
  });

  it("is empty for a problem with no checks, so the placeholder shows instead", () => {
    expect(seedChecks([], "class Solution:\n    def f(self):\n        pass\n")).toBe("");
  });
});
