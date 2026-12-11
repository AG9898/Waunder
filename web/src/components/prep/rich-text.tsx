/** Assistant Markdown, rendered as prose paragraphs and fenced code blocks only. */
import { paragraphs } from "../../lib/prep";
import { splitFences } from "../../lib/repo-task";

export function RichText({ text }: { text: string }) {
  return (
    <div className="repo-rich">
      {splitFences(text).map((segment, index) =>
        segment.kind === "code" ? (
          <pre key={index} className="repo-code">
            <code>{segment.text}</code>
          </pre>
        ) : (
          paragraphs(segment.text).map((para, p) => (
            <p key={`${index}-${p}`} className="repo-rich-para">
              {para}
            </p>
          ))
        ),
      )}
    </div>
  );
}
