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
    <div className="space-y-2">
      <label htmlFor="link-amount" className="text-xs font-semibold tracking-[0.12em] text-white/70 uppercase">
        You choose the amount
      </label>
      <div className="flex items-baseline gap-1 border-b border-white/30 pb-1 text-[3.4rem] big-text:text-[13vw] leading-none font-semibold tracking-[-0.035em] focus-within:border-white">
        <span aria-hidden className={cn(!value && "text-white/50")}>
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
          className="tabular w-full min-w-0 bg-transparent outline-none placeholder:text-white/40"
        />
      </div>
      <p id="link-amount-hint" role="status" className="min-h-5 text-sm text-white/75">
        {problem ?? (link.minimum && `${formatMoney(link.minimum)} or more`)}
      </p>
    </div>
  );
}
