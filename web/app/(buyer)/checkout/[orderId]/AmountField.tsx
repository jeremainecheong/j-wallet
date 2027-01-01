import type { PaymentLink } from "@/graphql/paymentLinks";
import { formatMoney, parseMoney, type Money } from "@/lib/money";
import { cn } from "@/lib/utils";

// What is wrong with a typed amount, or null when it can be paid.
export function amountProblem(link: PaymentLink, typed: string): string | null {
  const { minimum, maximum } = link;
  if (!minimum || !maximum) return null;
  const amount = parseMoney(typed, minimum.currency);
  if (!amount) return typed.trim() ? "Enter an amount like 5 or 5.50" : `${formatMoney(minimum)} or more`;
  if (BigInt(amount.amountMinor) < BigInt(minimum.amountMinor)) return `The least you can pay is ${formatMoney(minimum)}`;
  if (BigInt(amount.amountMinor) > BigInt(maximum.amountMinor)) return `The most you can pay is ${formatMoney(maximum)}`;
  return null;
}

const symbolOf = ({ currency }: Money) =>
  new Intl.NumberFormat("en-US", { style: "currency", currency }).formatToParts(0).find((part) => part.type === "currency")?.value ?? currency;

// The amount, typed straight into the checkout header at the size it is shown elsewhere.
export function AmountField({
  link,
  value,
  disabled,
  onChange,
}: {
  link: PaymentLink;
  value: string;
  disabled: boolean;
  onChange: (value: string) => void;
}) {
  const problem = amountProblem(link, value);
  return (
    <div>
      <label htmlFor="link-amount" className="text-vault-muted">
        You choose the amount
      </label>
      <div className="flex items-baseline gap-1 mt-1 border-b-2 border-current/25 pb-1.5 text-[3.75rem] big-text:text-[13vw] leading-none font-[650] tracking-[-0.045em] focus-within:border-current @3xl:text-[5.25rem]">
        <span aria-hidden className={cn(!value && "opacity-45")}>
          {link.minimum && symbolOf(link.minimum)}
        </span>
        <input
          id="link-amount"
          inputMode="decimal"
          autoComplete="off"
          autoFocus={!value}
          placeholder="0"
          maxLength={12}
          value={value}
          disabled={disabled}
          aria-describedby="link-amount-hint"
          aria-invalid={Boolean(value && problem) || undefined}
          onChange={(event) => onChange(event.target.value.replace(/[^\d.,]/g, ""))}
          className="tabular w-full min-w-0 bg-transparent outline-none placeholder:text-current placeholder:opacity-35"
        />
      </div>
      <p id="link-amount-hint" role="status" className="text-vault-muted mt-2 min-h-6">
        {problem ?? (link.minimum && `${formatMoney(link.minimum)} or more`)}
      </p>
    </div>
  );
}
