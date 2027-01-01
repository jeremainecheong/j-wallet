import { Lockup } from "@/components/shell/Logo";
import { restMoney } from "@/lib/merchant/format";
import { dayText } from "@/lib/reports/days";
import type { Statement } from "@/lib/reports/types";
import { heldText, statement as steps } from "@/lib/reports/view";
import { cn } from "@/lib/utils";

// The month as one sum, top to bottom, the way an owner reads it next to a bank statement. It prints as it stands.
export function StatementSheet({ statement, shop, address }: { statement: Statement; shop: string; address: string }) {
  const { totals, currency, opening, closing, accounts, from, to } = statement;
  const money = (amount: number) => restMoney(amount, currency);
  const long = (day: string) => dayText(day, { month: "long", day: "numeric", year: "numeric" });
  const sum = steps(totals, null).filter(({ key }) => key !== "kept");
  const held = accounts.filter((account) => account.closing !== 0);
  return (
    <section aria-label="Statement" className="rise-in max-w-3xl">
      <Lockup className="mb-7 hidden text-[1.7rem] text-[#455d49] print:flex" />
      <header className="flex flex-wrap items-start justify-between gap-x-8 gap-y-3 pb-7">
        <div className="min-w-0">
          <h2 className="font-display text-[2.1rem] leading-[0.95] break-words">{shop}</h2>
          <p className="text-muted-foreground mt-1 text-sm">{address}</p>
        </div>
        <p className="sm:text-right">
          <span className="block font-medium">Statement</span>
          <span className="text-muted-foreground">
            {long(from)} to {long(to)}
          </span>
        </p>
      </header>
      <table className="w-full border-t" data-testid="statement">
        <thead className="sr-only">
          <tr>
            <th scope="col">What</th>
            <th scope="col">Amount</th>
          </tr>
        </thead>
        <tbody>
          <Line name={`Held for you before ${dayText(from, { month: "long", day: "numeric" })}`} amount={money(opening)} strong />
          {sum.map((line) => (
            <Line key={line.key} name={line.label} amount={money(line.amount)} />
          ))}
          <Line name="Paid to your bank" amount={money(totals.payout_fees - totals.payouts)} />
          {totals.payout_fees > 0 && <Line name="Fees for instant payouts" amount={money(-totals.payout_fees)} />}
          <Line name={`Held for you after ${dayText(to, { month: "long", day: "numeric" })}`} amount={money(closing)} strong total />
        </tbody>
      </table>
      {held.length > 0 && (
        <div className="text-muted-foreground space-y-1.5 border-t py-6">
          <p className="text-foreground font-medium">Where the {money(closing)} was</p>
          {held.map((account) => (
            <p key={account.purpose} className="flex justify-between gap-4">
              <span>{heldText(account.purpose)}</span>
              <span className="tabular">{money(account.closing)}</span>
            </p>
          ))}
        </div>
      )}
      {(totals.tax !== 0 || totals.tips !== 0) && (
        <p className="text-muted-foreground border-t py-6 text-sm">
          After refunds, sales include {[totals.tax !== 0 && `${money(totals.tax)} of sales tax`, totals.tips !== 0 && `${money(totals.tips)} of tips`].filter(Boolean).join(" and ")}.
        </p>
      )}
    </section>
  );
}

function Line({ name, amount, strong, total }: { name: string; amount: string; strong?: boolean; total?: boolean }) {
  return (
    <tr className={cn("border-b last:border-b-0", strong && "font-semibold", total && "border-t-foreground border-t-2 text-lg")}>
      <th scope="row" className={cn("py-4 pr-4 text-left text-balance print:py-2.5", !strong && "font-normal")}>
        {name}
      </th>
      <td className="tabular py-4 text-right whitespace-nowrap print:py-2.5">{amount}</td>
    </tr>
  );
}
