import { describe, expect, it } from "vitest";

import type { Block, Inline } from "./markdown";
import { parseInline, parseMarkdown, safeHref } from "./markdown";

/** A readable shape for an assertion: "heading(2): Pattern". */
function sketch(blocks: Block[]): string[] {
  return blocks.map((block) => {
    switch (block.kind) {
      case "heading":
        return `heading(${block.level}): ${text(block.children)}`;
      case "paragraph":
        return `para: ${text(block.children)}`;
      case "code":
        return `code(${block.lang}): ${block.text}`;
      case "rule":
        return "rule";
      case "quote":
        return `quote: ${sketch(block.children).join(" | ")}`;
      case "list":
        return `${block.ordered ? "ol" : "ul"}: ${block.items
          .map((item) => sketch(item).join(" | "))
          .join(" / ")}`;
    }
  });
}

function text(nodes: Inline[]): string {
  return nodes
    .map((node) => {
      switch (node.kind) {
        case "text":
          return node.text;
        case "code":
          return `\`${node.text}\``;
        case "link":
          return `[${text(node.children)}](${node.href})`;
        case "strong":
          return `**${text(node.children)}**`;
        case "em":
          return `*${text(node.children)}*`;
        case "strike":
          return `~~${text(node.children)}~~`;
      }
    })
    .join("");
}

describe("parseMarkdown", () => {
  it("reads the shape of a real note instead of one long paragraph", () => {
    // The note that prompted this: headings and bullets written on their own lines.
    const note = [
      "## Pattern",
      "Hash set of values already seen (check before adding).",
      "",
      "## Where I got stuck",
      "- Brute force: `for i in nums` gives values, but I used `i` as a position.",
      "- Missing colon on the `if`; `true` must be `True`.",
      "",
      "## Takeaways",
      "- Empty set is `set()`, not `{}` (that is a dict).",
    ].join("\n");

    expect(sketch(parseMarkdown(note))).toEqual([
      "heading(2): Pattern",
      "para: Hash set of values already seen (check before adding).",
      "heading(2): Where I got stuck",
      "ul: para: Brute force: `for i in nums` gives values, but I used `i` as a position. / para: Missing colon on the `if`; `true` must be `True`.",
      "heading(2): Takeaways",
      "ul: para: Empty set is `set()`, not `{}` (that is a dict).",
    ]);
  });

  it("keeps a fenced block whole, including blank lines and markup inside it", () => {
    const blocks = parseMarkdown("Before\n\n```python\ndef f():\n\n    # *not* emphasis\n    pass\n```\n\nAfter");
    expect(sketch(blocks)).toEqual([
      "para: Before",
      "code(python): def f():\n\n    # *not* emphasis\n    pass",
      "para: After",
    ]);
  });

  it("nests a list inside its parent item", () => {
    const blocks = parseMarkdown("- outer\n    - inner one\n    - inner two\n- next");
    expect(sketch(blocks)).toEqual([
      "ul: para: outer | ul: para: inner one / para: inner two / para: next",
    ]);
  });

  it("reads ordered lists, their starting number, quotes and rules", () => {
    expect(sketch(parseMarkdown("3. third\n4. fourth"))).toEqual([
      "ol: para: third / para: fourth",
    ]);
    expect(parseMarkdown("3. third")[0]).toMatchObject({ kind: "list", ordered: true, start: 3 });
    expect(sketch(parseMarkdown("> quoted\n> still quoted"))).toEqual([
      "quote: para: quoted\nstill quoted",
    ]);
    expect(sketch(parseMarkdown("a\n\n---\n\nb"))).toEqual(["para: a", "rule", "para: b"]);
  });

  it("treats a bare line as a paragraph rather than losing it", () => {
    expect(sketch(parseMarkdown("just text"))).toEqual(["para: just text"]);
    expect(parseMarkdown("")).toEqual([]);
    expect(parseMarkdown("   \n\n  ")).toEqual([]);
  });
});

describe("parseInline", () => {
  it("reads code, emphasis, strikethrough and links", () => {
    expect(text(parseInline("a `b` c"))).toBe("a `b` c");
    expect(text(parseInline("**bold** and *soft*"))).toBe("**bold** and *soft*");
    expect(text(parseInline("~~gone~~"))).toBe("~~gone~~");
    expect(text(parseInline("[LeetCode](https://leetcode.com/x)"))).toBe(
      "[LeetCode](https://leetcode.com/x)",
    );
  });

  it("leaves code spans alone, so markup inside them is literal", () => {
    const nodes = parseInline("`a_b_c` and `**x**`");
    expect(nodes.filter((n) => n.kind === "code").map((n) => n.text)).toEqual([
      "a_b_c",
      "**x**",
    ]);
  });

  it("does not italicise an underscore inside a word", () => {
    // `scoring_status` and `match_score` in one sentence used to become one emphasised run.
    expect(text(parseInline("scoring_status and match_score"))).toBe(
      "scoring_status and match_score",
    );
    expect(text(parseInline("_leading_ counts"))).toBe("*leading* counts");
  });

  it("links a bare URL without swallowing the punctuation after it", () => {
    expect(text(parseInline("see https://neetcode.io/problems/x."))).toBe(
      "see [https://neetcode.io/problems/x](https://neetcode.io/problems/x).",
    );
  });

  it("refuses a href that could execute, leaving the source visible", () => {
    expect(safeHref("javascript:alert(1)")).toBeNull();
    expect(safeHref("data:text/html,<script>")).toBeNull();
    expect(safeHref("https://x.test")).toBe("https://x.test");
    expect(safeHref("mailto:a@b.test")).toBe("mailto:a@b.test");
    expect(text(parseInline("[x](javascript:alert(1))"))).toContain("javascript");
    expect(parseInline("[x](javascript:alert(1))").every((n) => n.kind === "text")).toBe(true);
  });
});
