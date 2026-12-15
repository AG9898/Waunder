/**
 * A deterministic tidy for the Python in the solution editor. Not a formatter in Black's sense
 * — it never re-wraps a line, moves a token or touches the inside of a statement, because
 * doing that correctly needs a parser and getting it wrong would quietly rewrite the owner's
 * answer. It fixes only what pasting from a judge or a terminal leaves behind: tabs mixed with
 * spaces, trailing whitespace, stray blank lines and a missing final newline.
 */

/** Python's four spaces: what the editor inserts on Tab and what a tidy normalises to. */
export const INDENT = "    ";

/** A tab is one indent level wherever it leads a line; tabs inside a string are left alone. */
function normaliseIndent(line: string): string {
  const match = /^[ \t]+/.exec(line);
  if (match === null) return line;
  return match[0].replaceAll("\t", INDENT) + line.slice(match[0].length);
}

export function tidyPython(source: string): string {
  const lines = source
    .replace(/\r\n?/g, "\n")
    .split("\n")
    .map((line) => normaliseIndent(line).replace(/[ \t]+$/, ""));

  const out: string[] = [];
  let blanks = 0;
  for (const line of lines) {
    if (line === "") {
      blanks += 1;
      // Two blank lines separate top-level definitions; more than that is just scrolling.
      if (out.length > 0 && blanks <= 2) out.push(line);
      continue;
    }
    blanks = 0;
    out.push(line);
  }
  while (out.length > 0 && out[out.length - 1] === "") out.pop();

  return out.length === 0 ? "" : `${out.join("\n")}\n`;
}

/** Whether a tidy would change anything, so the button can say so instead of lying. */
export function needsTidy(source: string): boolean {
  return tidyPython(source) !== source;
}

/**
 * The checks typed into the scratch pad, one per line: each is evaluated on its own against
 * the solution and timed separately, which is what lets the panel say which case failed and
 * how long it took rather than giving one verdict for the lot. Blank lines and `#` comments
 * are not checks.
 */
export function splitCases(scratch: string): string[] {
  return scratch
    .split("\n")
    .map((line) => line.trim())
    .filter((line) => line !== "" && !line.startsWith("#"));
}

/** Storage key for one problem's scratch pad, so it survives leaving and returning. */
export function scratchKey(slug: string): string {
  return `waunder.prepScratch.${slug}`;
}
