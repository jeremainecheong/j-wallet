import { Lockup } from "@/components/shell/Logo";
import type { StatementMonth } from "@/graphql/statements";
import { formatMoney } from "@/lib/money";
import { monthTitle } from "@/lib/spending";

// The newest statement as it lies on a desk, with the ones before it underneath. The same figures are in the list beside it.
export const StatementSheets = ({ months, className = "" }: { months: StatementMonth[]; className?: string }) => {
  const [{ month, opening, closing, moneyIn, moneyOut }] = months;
  const rows = [
    ["Before", opening, ""],
    ["In", moneyIn, "+"],
    ["Out", moneyOut, "-"],
  ] as const;
  return (
    <div aria-hidden className={`sheets relative w-64 text-[#161a17] ${className}`}>
      {months.length > 2 && <span className="sheet absolute inset-0 rounded-[0.35rem] bg-[#e6e9e1]" style={{ "--turn": "5deg", "--out": "9%" } as React.CSSProperties} />}
      {months.length > 1 && <span className="sheet absolute inset-0 rounded-[0.35rem] bg-[#f1f3ed]" style={{ "--turn": "-3.5deg", "--out": "-8%" } as React.CSSProperties} />}
      <div className="relative rounded-[0.35rem] bg-[#fdfdfb] p-5 shadow-[0_1px_2px_#161a1726,0_18px_26px_-14px_#161a174d]">
        <Lockup className="text-[0.85rem] text-[#455d49]" />
        <p className="mt-5 font-display text-[1.35rem] leading-none">{monthTitle(month)}</p>
        <dl className="mt-5 text-sm">
          {rows.map(([label, amount, sign]) => (
            <div key={label} className="flex justify-between border-t border-[#161a171f] py-1.5">
              <dt className="text-[#59605a]">{label}</dt>
              <dd className="tabular">
                {sign}
                {formatMoney(amount)}
              </dd>
            </div>
          ))}
        </dl>
        <p className="border-t-2 border-[#161a17] pt-3 text-right font-figure text-[1.9rem] leading-none">{formatMoney(closing)}</p>
      </div>
    </div>
  );
};
