import { describe, expect, it } from "vitest";

import { needsTidy, splitCases, tidyPython } from "./python-format";

describe("tidyPython", () => {
  it("turns leading tabs into four spaces", () => {
    expect(tidyPython("def f():\n\tif x:\n\t\treturn 1\n")).toBe(
      "def f():\n    if x:\n        return 1\n",
    );
  });

  it("leaves a tab inside a string alone", () => {
    expect(tidyPython('s = "a\tb"\n')).toBe('s = "a\tb"\n');
  });

  it("strips trailing whitespace and settles the blank lines", () => {
    // Two blank lines survive (they separate top-level definitions); a fifth does not.
    expect(tidyPython("a = 1   \n\n\n\n\nb = 2\n")).toBe("a = 1\n\n\nb = 2\n");
    expect(tidyPython("a = 1\n\nb = 2\n")).toBe("a = 1\n\nb = 2\n");
    expect(tidyPython("\n\nx = 1")).toBe("x = 1\n");
    expect(tidyPython("x = 1\n\n\n")).toBe("x = 1\n");
    expect(tidyPython("")).toBe("");
    expect(tidyPython("\n  \n")).toBe("");
  });

  it("never reflows a line, however long or oddly spaced", () => {
    const line = "result = [ x  for x in range(100) if x%2==0 and x>10 ]\n";
    expect(tidyPython(line)).toBe(line);
  });

  it("is idempotent, so the button stops offering itself", () => {
    const messy = "\tdef f():\t\n\t\treturn 1\n\n\n\n";
    const once = tidyPython(messy);
    expect(tidyPython(once)).toBe(once);
    expect(needsTidy(messy)).toBe(true);
    expect(needsTidy(once)).toBe(false);
  });
});

describe("splitCases", () => {
  it("takes one check per line, ignoring blanks and comments", () => {
    expect(splitCases("a == 1\n\n  b == 2  \n# a note\n")).toEqual(["a == 1", "b == 2"]);
  });

  it("is empty when nothing was typed, so a run is just a compile check", () => {
    expect(splitCases("")).toEqual([]);
    expect(splitCases("  \n# only a comment\n")).toEqual([]);
  });
});
