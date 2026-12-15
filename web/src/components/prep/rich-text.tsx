/**
 * Markdown, rendered as React elements by `lib/markdown` — headings, lists, block quotes,
 * rules, fenced code and inline emphasis/code/links. Nothing is ever set as HTML, so neither a
 * note nor an assistant reply can inject markup. Links open in a new tab with `noreferrer`.
 */
import type { Block, Inline } from "../../lib/markdown";
import { parseMarkdown, tightItem } from "../../lib/markdown";

export function RichText({ text }: { text: string }) {
  return (
    <div className="repo-rich">
      <Blocks blocks={parseMarkdown(text)} />
    </div>
  );
}

function Blocks({ blocks }: { blocks: Block[] }) {
  return blocks.map((block, index) => <BlockView key={index} block={block} />);
}

function BlockView({ block }: { block: Block }) {
  switch (block.kind) {
    case "heading": {
      const Tag = `h${Math.min(block.level + 2, 6)}` as "h3" | "h4" | "h5" | "h6";
      return (
        <Tag className={`repo-rich-head repo-rich-head--${block.level}`}>
          <Inlines nodes={block.children} />
        </Tag>
      );
    }
    case "paragraph":
      return (
        <p className="repo-rich-para">
          <Inlines nodes={block.children} />
        </p>
      );
    case "code":
      return (
        <pre className="repo-code">
          <code>{block.text}</code>
        </pre>
      );
    case "rule":
      return <hr className="repo-rich-rule" />;
    case "quote":
      return (
        <blockquote className="repo-rich-quote">
          <Blocks blocks={block.children} />
        </blockquote>
      );
    case "list": {
      const items = block.items.map((item, index) => {
        const tight = tightItem(item);
        return (
          <li key={index} className="repo-rich-item">
            {tight === null ? <Blocks blocks={item} /> : <Inlines nodes={tight} />}
          </li>
        );
      });
      return block.ordered ? (
        <ol className="repo-rich-list" start={block.start}>
          {items}
        </ol>
      ) : (
        <ul className="repo-rich-list">{items}</ul>
      );
    }
  }
}

function Inlines({ nodes }: { nodes: Inline[] }) {
  return nodes.map((node, index) => <InlineView key={index} node={node} />);
}

function InlineView({ node }: { node: Inline }) {
  switch (node.kind) {
    case "text":
      return node.text;
    case "code":
      return <code className="repo-rich-code">{node.text}</code>;
    case "strong":
      return (
        <strong>
          <Inlines nodes={node.children} />
        </strong>
      );
    case "em":
      return (
        <em>
          <Inlines nodes={node.children} />
        </em>
      );
    case "strike":
      return (
        <s>
          <Inlines nodes={node.children} />
        </s>
      );
    case "link":
      return (
        <a href={node.href} target="_blank" rel="noreferrer noopener">
          <Inlines nodes={node.children} />
        </a>
      );
  }
}
