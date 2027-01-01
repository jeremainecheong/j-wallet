import { formatMoney, type Money } from "@/lib/money";
import { cn } from "@/lib/utils";

const DIGITS = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9];

// An amount whose digits roll like a till counter: up from zero when it appears, then straight to each new value.
// Only transforms move, so React renders once per change and the browser does the rest. The plain text is there for
// screen readers and tests.
export function RollingMoney({ amount, className, testId }: { amount: Money; className?: string; testId?: string }) {
  const text = formatMoney(amount);
  return (
    <span className={cn("relative inline-flex whitespace-nowrap", className)}>
      <span className="sr-only" data-testid={testId}>
        {text}
      </span>
      <Rolling text={text} />
    </span>
  );
}

/** The same for any text with digits in it, for the eye alone. */
export function Rolling({ text, className }: { text: string; className?: string }) {
  const parts = text.match(/\d|\D+/g) ?? [];
  return (
    <span aria-hidden className={cn("tabular inline-flex whitespace-pre", className)}>
      {parts.map((char, i) => {
        // Keyed from the right, so cents stay cents when the amount gains a digit.
        const place = parts.length - i;
        if (!/\d/.test(char)) return <span key={`${place}${char}`}>{char}</span>;
        return (
          <span key={place} className="roll">
            <span className="roll-strip" style={{ "--n": Number(char), "--place": place } as React.CSSProperties}>
              {DIGITS.map((n) => (
                <span key={n}>{n}</span>
              ))}
            </span>
          </span>
        );
      })}
    </span>
  );
}
