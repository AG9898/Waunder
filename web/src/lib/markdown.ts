/**
 * A small Markdown parser for the text the owner writes (problem notes) and the text the
 * assistant writes (repository-task chat). It produces a tree that `components/prep/rich-text`
 * renders as React elements — never HTML — so no sanitizer is needed and no raw markup from a
 * model can reach the DOM. Deliberately a subset of CommonMark: headings, fenced code, lists
 * (nested), block quotes, rules, paragraphs, and inline code/emphasis/strikethrough/links.
 *
 * Anything it does not recognise stays visible as the literal text that was typed, which is the
 * right failure for a notes field: a note is never silently swallowed.
 */

export type Inline =
  | { kind: "text"; text: string }
  | { kind: "code"; text: string }
  | { kind: "strong"; children: Inline[] }
  | { kind: "em"; children: Inline[] }
  | { kind: "strike"; children: Inline[] }
  | { kind: "link"; href: string; children: Inline[] };

export type Block =
  | { kind: "heading"; level: number; children: Inline[] }
  | { kind: "paragraph"; children: Inline[] }
  | { kind: "code"; lang: string; text: string }
  | { kind: "list"; ordered: boolean; start: number; items: Block[][] }
  | { kind: "quote"; children: Block[] }
  | { kind: "rule" };

const FENCE = /^ {0,3}(`{3,}|~{3,})\s*([\w+-]*)/;
const HEADING = /^ {0,3}(#{1,6})\s+(.*?)\s*#*\s*$/;
const RULE = /^ {0,3}([-*_])[ \t]*(?:\1[ \t]*){2,}$/;
const QUOTE = /^ {0,3}> ?/;
const BULLET = /^([ \t]*)([-*+])[ \t]+(.*)$/;
const ORDERED = /^([ \t]*)(\d{1,9})[.)][ \t]+(.*)$/;

/** Leading tabs confuse the indentation arithmetic lists depend on; code fences keep theirs. */
function expandLeadingTabs(line: string): string {
  const indent = /^[ \t]*/.exec(line)?.[0] ?? "";
  return indent.replaceAll("\t", "    ") + line.slice(indent.length);
}

function indentWidth(text: string): number {
  return (/^[ \t]*/.exec(text)?.[0] ?? "").replaceAll("\t", "    ").length;
}

function isBlockStart(line: string): boolean {
  return (
    line.trim() === "" ||
    FENCE.test(line) ||
    HEADING.test(line) ||
    RULE.test(line) ||
    QUOTE.test(line) ||
    BULLET.test(line) ||
    ORDERED.test(line)
  );
}

export function parseMarkdown(markdown: string): Block[] {
  return parseLines(markdown.replace(/\r\n?/g, "\n").split("\n"));
}

function parseLines(lines: string[]): Block[] {
  const blocks: Block[] = [];
  let i = 0;

  while (i < lines.length) {
    const raw = lines[i] ?? "";
    const line = expandLeadingTabs(raw);

    if (line.trim() === "") {
      i += 1;
      continue;
    }

    const fence = FENCE.exec(line);
    if (fence) {
      const marker = fence[1] ?? "```";
      const body: string[] = [];
      i += 1;
      while (i < lines.length) {
        const current = lines[i] ?? "";
        const close = /^ {0,3}(`{3,}|~{3,})\s*$/.exec(current);
        if (close && (close[1] ?? "")[0] === marker[0] && (close[1] ?? "").length >= marker.length) {
          i += 1;
          break;
        }
        body.push(current);
        i += 1;
      }
      blocks.push({ kind: "code", lang: fence[2] ?? "", text: body.join("\n") });
      continue;
    }

    if (RULE.test(line)) {
      blocks.push({ kind: "rule" });
      i += 1;
      continue;
    }

    const heading = HEADING.exec(line);
    if (heading) {
      blocks.push({
        kind: "heading",
        level: (heading[1] ?? "#").length,
        children: parseInline(heading[2] ?? ""),
      });
      i += 1;
      continue;
    }

    if (QUOTE.test(line)) {
      const body: string[] = [];
      while (i < lines.length) {
        const current = expandLeadingTabs(lines[i] ?? "");
        if (QUOTE.test(current)) body.push(current.replace(QUOTE, ""));
        else if (current.trim() !== "" && !isBlockStart(current)) body.push(current); // lazy continuation
        else break;
        i += 1;
      }
      blocks.push({ kind: "quote", children: parseLines(body) });
      continue;
    }

    if (BULLET.test(line) || ORDERED.test(line)) {
      const list = readList(lines, i);
      blocks.push(list.block);
      i = list.next;
      continue;
    }

    const body: string[] = [];
    while (i < lines.length) {
      const current = expandLeadingTabs(lines[i] ?? "");
      if (isBlockStart(current)) break;
      body.push(current.trim());
      i += 1;
    }
    blocks.push({ kind: "paragraph", children: parseInline(body.join("\n")) });
  }

  return blocks;
}

/**
 * One run of items at the same marker kind. A line indented past the item's own marker belongs
 * to that item (so a nested list recurses through `parseLines`); anything less ends the list.
 */
function readList(lines: string[], start: number): { block: Block; next: number } {
  const first = expandLeadingTabs(lines[start] ?? "");
  const ordered = !BULLET.test(first) && ORDERED.test(first);
  const firstMatch = (ordered ? ORDERED : BULLET).exec(first);
  const baseIndent = indentWidth(firstMatch?.[1] ?? "");
  const startNumber = ordered ? Number(firstMatch?.[2] ?? "1") : 1;
  const items: Block[][] = [];
  let i = start;
  let current: string[] | null = null;
  let contentIndent = 0;

  const flush = () => {
    if (current !== null) items.push(parseLines(current));
    current = null;
  };

  while (i < lines.length) {
    const line = expandLeadingTabs(lines[i] ?? "");

    if (line.trim() === "") {
      // A blank line only ends the list if the next line leaves the item's content column.
      const nextLine = expandLeadingTabs(lines[i + 1] ?? "");
      if (nextLine.trim() === "" || indentWidth(nextLine) <= baseIndent) {
        const starts = BULLET.exec(nextLine) ?? ORDERED.exec(nextLine);
        if (!starts || indentWidth(starts[1] ?? "") !== baseIndent) break;
      }
      current?.push("");
      i += 1;
      continue;
    }

    const match = (ordered ? ORDERED : BULLET).exec(line) ?? BULLET.exec(line) ?? ORDERED.exec(line);
    if (match && indentWidth(match[1] ?? "") === baseIndent) {
      const sameKind = ordered ? ORDERED.test(line) && !BULLET.test(line) : BULLET.test(line);
      if (!sameKind) break;
      flush();
      const text = match[3] ?? "";
      // `(.*)$` makes the item text the line's suffix, so what precedes it is the content column.
      contentIndent = line.length - text.length;
      current = [text];
      i += 1;
      continue;
    }

    if (current !== null && indentWidth(line) > baseIndent) {
      current.push(line.slice(Math.min(indentWidth(line), contentIndent)));
      i += 1;
      continue;
    }

    break;
  }

  flush();
  return { block: { kind: "list", ordered, start: startNumber, items }, next: i };
}

// Source, not a shared RegExp: parseInline recurses into the content of every emphasis and
// link, and a nested call on one `g` regex would rewind the outer scan's lastIndex and make it
// re-read text it had already consumed, forever.
const INLINE_SOURCE = [
    "(`+)([\\s\\S]*?)\\1", // 1,2 code span
    "!?\\[([^\\]]*)\\]\\(\\s*<?([^)\\s>]*)>?(?:\\s+\"[^\"]*\")?\\s*\\)", // 3,4 link
    "(\\*\\*|__)(?=\\S)([\\s\\S]*?\\S)\\5", // 5,6 strong
    "(~~)(?=\\S)([\\s\\S]*?\\S)\\7", // 7,8 strikethrough
    "(\\*|_)(?=\\S)([\\s\\S]*?\\S)\\9", // 9,10 emphasis
    "<((?:https?://|mailto:)[^>\\s]+)>", // 11 autolink
  "((?:https?://)[^\\s<>()\\[\\]]*[^\\s<>()\\[\\].,;:!?'\"])", // 12 bare URL
].join("|");

/** Only schemes that cannot execute script; anything else is left as literal text. */
export function safeHref(href: string): string | null {
  const trimmed = href.trim();
  if (trimmed === "") return null;
  if (/^(https?:\/\/|mailto:)/i.test(trimmed)) return trimmed;
  if (/^[/#]/.test(trimmed)) return trimmed;
  return null;
}

export function parseInline(text: string): Inline[] {
  const out: Inline[] = [];
  let last = 0;

  const push = (value: string) => {
    if (value === "") return;
    const previous = out[out.length - 1];
    if (previous?.kind === "text") previous.text += value;
    else out.push({ kind: "text", text: value });
  };

  const scanner = new RegExp(INLINE_SOURCE, "g");
  for (let match = scanner.exec(text); match !== null; match = scanner.exec(text)) {
    const before = text.slice(last, match.index);

    // `snake_case_names` must not become emphasis: an underscore run glued to a word is text.
    if ((match[9] === "_" || match[5] === "__") && /\w$/.test(before)) continue;

    push(before);
    last = match.index + match[0].length;

    if (match[2] !== undefined) {
      out.push({ kind: "code", text: match[2].replace(/^ (.*) $/, "$1") });
    } else if (match[4] !== undefined) {
      const href = safeHref(match[4]);
      if (href === null) push(match[0]);
      else out.push({ kind: "link", href, children: parseInline(match[3] ?? "") });
    } else if (match[6] !== undefined) {
      out.push({ kind: "strong", children: parseInline(match[6]) });
    } else if (match[8] !== undefined) {
      out.push({ kind: "strike", children: parseInline(match[8]) });
    } else if (match[10] !== undefined) {
      out.push({ kind: "em", children: parseInline(match[10]) });
    } else if (match[11] !== undefined) {
      out.push({ kind: "link", href: match[11], children: [{ kind: "text", text: match[11] }] });
    } else if (match[12] !== undefined) {
      out.push({ kind: "link", href: match[12], children: [{ kind: "text", text: match[12] }] });
    }
  }

  push(text.slice(last));
  return out;
}

/** True when a list item is a single paragraph, which renders without a nested `<p>`. */
export function tightItem(blocks: Block[]): Inline[] | null {
  const only = blocks.length === 1 ? blocks[0] : undefined;
  return only?.kind === "paragraph" ? only.children : null;
}
