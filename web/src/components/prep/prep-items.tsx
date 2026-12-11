/**
 * One on-screen practice item, in the shape the real assessment presents it. Each view is
 * controlled: it renders `value` and reports a new answer through `onChange`, and the runner
 * owns the responses. The answer shapes are the ones `AssessmentPrep::Responses` accepts.
 */
import type { PrepItem } from "../../api/schemas";
import {
  LIKERT_SCALE,
  PAIR_SCALE,
  RATE_SCALE,
  moveRank,
  paragraphs,
  mostLeastValue,
  rankValue,
  rateValue,
} from "../../lib/prep";

interface ItemProps {
  item: PrepItem;
  value: unknown;
  onChange: (value: unknown) => void;
}

const CHANNEL_LABELS: Record<string, string> = {
  email: "Email",
  chat: "Chat",
  meeting: "Meeting",
  ticket: "Ticket",
  dashboard: "Dashboard",
  code_review: "Code review",
  doc: "Document",
};

export function SimulationItem({ item, value, onChange }: ItemProps) {
  return (
    <div className="prep-item">
      <article className="prep-message">
        <header className="prep-message-head">
          <span className="prep-channel">{CHANNEL_LABELS[item.channel] ?? item.channel}</span>
          <span className="prep-from">{item.from}</span>
        </header>
        <h2 className="prep-subject">{item.subject}</h2>
        {paragraphs(item.context).map((block) => (
          <p key={block} className="prep-context">
            {block}
          </p>
        ))}
        {item.exhibit ? <pre className="prep-exhibit">{item.exhibit}</pre> : null}
      </article>
      <p className="prep-prompt">{item.prompt}</p>
      {item.type === "rate" ? <RateInput item={item} value={value} onChange={onChange} /> : null}
      {item.type === "mostleast" ? (
        <MostLeastInput item={item} value={value} onChange={onChange} />
      ) : null}
      {item.type === "choice" ? (
        <ChoiceInput item={item} value={value} onChange={onChange} />
      ) : null}
      {item.type === "rank" ? <RankInput item={item} value={value} onChange={onChange} /> : null}
    </div>
  );
}

function RateInput({ item, value, onChange }: ItemProps) {
  const ratings = rateValue(value);
  return (
    <ul className="prep-options">
      {item.options.map((option) => (
        <li key={option.id} className="prep-option">
          <p className="prep-option-text">{option.text}</p>
          <div
            className="prep-scale prep-scale--4"
            role="radiogroup"
            aria-label={`Rate: ${option.text}`}
          >
            {RATE_SCALE.map((label, index) => (
              <button
                key={label}
                type="button"
                role="radio"
                aria-checked={ratings[option.id] === index + 1}
                className={
                  ratings[option.id] === index + 1 ? "prep-scale-btn is-selected" : "prep-scale-btn"
                }
                onClick={() => onChange({ ...ratings, [option.id]: index + 1 })}
              >
                {label}
              </button>
            ))}
          </div>
        </li>
      ))}
    </ul>
  );
}

function MostLeastInput({ item, value, onChange }: ItemProps) {
  const current = mostLeastValue(value);
  return (
    <ul className="prep-options">
      {item.options.map((option) => (
        <li key={option.id} className="prep-option prep-option--mostleast">
          <p className="prep-option-text">{option.text}</p>
          <div className="prep-mostleast">
            <button
              type="button"
              aria-pressed={current.most === option.id}
              className={
                current.most === option.id ? "prep-scale-btn is-selected" : "prep-scale-btn"
              }
              onClick={() =>
                onChange({
                  most: option.id,
                  least: current.least === option.id ? undefined : current.least,
                })
              }
            >
              Most effective
            </button>
            <button
              type="button"
              aria-pressed={current.least === option.id}
              className={
                current.least === option.id
                  ? "prep-scale-btn is-selected is-least"
                  : "prep-scale-btn"
              }
              onClick={() =>
                onChange({
                  least: option.id,
                  most: current.most === option.id ? undefined : current.most,
                })
              }
            >
              Least effective
            </button>
          </div>
        </li>
      ))}
    </ul>
  );
}

function ChoiceInput({ item, value, onChange }: ItemProps) {
  return (
    <ul className="prep-options" role="radiogroup" aria-label={item.prompt}>
      {item.options.map((option) => (
        <li key={option.id}>
          <button
            type="button"
            role="radio"
            aria-checked={value === option.id}
            className={value === option.id ? "prep-choice is-selected" : "prep-choice"}
            onClick={() => onChange(option.id)}
          >
            {option.text}
          </button>
        </li>
      ))}
    </ul>
  );
}

function RankInput({ item, value, onChange }: ItemProps) {
  const order = rankValue(item, value);
  const textById = new Map(item.options.map((option) => [option.id, option.text]));
  return (
    <ol className="prep-rank">
      {order.map((id, index) => (
        <li key={id} className="prep-rank-row">
          <span className="prep-rank-pos">{index + 1}</span>
          <span className="prep-rank-text">{textById.get(id)}</span>
          <span className="prep-rank-moves">
            <button
              type="button"
              aria-label="Move up"
              disabled={index === 0}
              onClick={() => onChange(moveRank(order, index, -1))}
            >
              ↑
            </button>
            <button
              type="button"
              aria-label="Move down"
              disabled={index === order.length - 1}
              onClick={() => onChange(moveRank(order, index, 1))}
            >
              ↓
            </button>
          </span>
        </li>
      ))}
    </ol>
  );
}

export function StyleItem({ item, value, onChange }: ItemProps) {
  if (item.type === "likert") {
    return (
      <div className="prep-item prep-item--style">
        <p className="prep-statement">{item.text}</p>
        <div className="prep-scale prep-scale--5" role="radiogroup" aria-label={item.text}>
          {LIKERT_SCALE.map((label, index) => (
            <button
              key={label}
              type="button"
              role="radio"
              aria-checked={value === index + 1}
              className={value === index + 1 ? "prep-scale-btn is-selected" : "prep-scale-btn"}
              onClick={() => onChange(index + 1)}
            >
              {label}
            </button>
          ))}
        </div>
      </div>
    );
  }

  return (
    <div className="prep-item prep-item--style">
      <div className="prep-pair">
        <p className="prep-statement prep-statement--a">
          <span className="prep-statement-tag">A</span>
          {item.left}
        </p>
        <p className="prep-statement prep-statement--b">
          <span className="prep-statement-tag">B</span>
          {item.right}
        </p>
      </div>
      <div className="prep-scale prep-scale--4" role="radiogroup" aria-label="Which describes you?">
        {PAIR_SCALE.map((label, index) => (
          <button
            key={label}
            type="button"
            role="radio"
            aria-checked={value === index + 1}
            className={value === index + 1 ? "prep-scale-btn is-selected" : "prep-scale-btn"}
            onClick={() => onChange(index + 1)}
          >
            {label}
          </button>
        ))}
      </div>
    </div>
  );
}
