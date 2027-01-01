"use client";

// What went to shops, month by month, and the budgets that keep count.
import { ChevronRight, Loader2, Plus } from "@/components/icons";
import { useState } from "react";
import { toast } from "sonner";
import { MerchantAvatar } from "@/components/buyer/MerchantAvatar";
import { RollingMoney } from "@/components/motion/RollingMoney";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Skeleton } from "@/components/ui/skeleton";
import { SET_BUDGET_MUTATION, type Budget, type SetBudgetData, type SetBudgetInput } from "@/graphql/spending";
import { graphql } from "@/lib/graphql";
import { formatMoney, parseMoney } from "@/lib/money";
import { budgetFor, budgetState, comparison, heights, monthName, monthShort } from "@/lib/spending";
import { cn } from "@/lib/utils";
import { AmountField, DidNotLoad, MoveError, Nothing, Section, ViewHeader } from "./parts";
import { useSpending } from "./useSpending";
import { useWalletMove } from "./useWalletMove";
import { timeZone } from "./WhenField";

// Null shop: the budget on everything.
type Editing = { shop: { id: string; name: string } | null; budget: Budget | undefined };

export function SpendingView({ currency, version }: { currency: string; version: number }) {
  const { spending, failed, reload } = useSpending(currency, version);
  const [picked, setPicked] = useState<number | null>(null);
  const [editing, setEditing] = useState<Editing | null>(null);
  if (!spending) return failed ? <DidNotLoad what="Your spending" onRetry={reload} /> : <Skeleton className="h-96 rounded-[1.75rem]" />;

  const { months, budgets } = spending;
  const index = picked ?? months.length - 1;
  const month = months[index];
  const current = index === months.length - 1;
  const overall = budgetFor(spending, null);
  const bars = heights(months);
  // Budgets at shops not visited yet this month.
  const quiet = current ? budgets.filter(({ merchantId }) => merchantId && !month.shops.some((shop) => shop.merchantId === merchantId)) : [];
  return (
    <div className="space-y-11">
      <div className="space-y-5">
        <ViewHeader quiet title="Spending" />
        <section className="dark bg-navy rounded-[1.75rem] p-6 lg:grid lg:grid-cols-[minmax(0,1fr)_minmax(0,1.2fr)] lg:items-end lg:gap-16 lg:p-10" aria-label="By month">
          <div className="lg:self-start">
            <p className="text-muted-foreground">{current ? `${monthName(month.month)} so far` : monthName(month.month)}</p>
            <RollingMoney amount={month.amount} testId="month-total" className="mt-2 text-[3.5rem] leading-none font-semibold tracking-[-0.045em] big-text:text-[14vw] md:text-[4.5rem]" />
            <p className="text-muted-foreground mt-4 min-h-6">{comparison(months, index)}</p>
          </div>
          <div className="mt-7 grid grid-cols-6 gap-2 lg:mt-0 lg:gap-4">
            {months.map(({ month: name, amount }, i) => (
              <button
                key={name}
                type="button"
                aria-pressed={i === index}
                onClick={() => setPicked(i)}
                className="focus-visible:ring-ring group flex flex-col items-center gap-2.5 rounded-xl outline-none focus-visible:ring-[3px]"
              >
                <span className="relative h-32 w-full overflow-hidden rounded-[0.625rem] bg-white/8 lg:h-48">
                  <span
                    className={cn("bar-in absolute inset-0 rounded-[0.625rem] transition-colors duration-200", i === index ? "bg-[#f7e8ae]" : "bg-white/25 group-hover:bg-white/40")}
                    style={{ "--fill": `${100 - bars[i]}%`, "--i": i } as React.CSSProperties}
                  />
                </span>
                <span className={cn("text-sm big-text:text-[5vw]", i === index ? "font-semibold" : "text-muted-foreground")}>{monthShort(name)}</span>
                <span className="sr-only">{formatMoney(amount)}</span>
              </button>
            ))}
          </div>
        </section>
      </div>
      <div className="space-y-11 lg:grid lg:grid-cols-[minmax(0,1.5fr)_minmax(0,1fr)] lg:gap-x-18 lg:space-y-0">
        <Section title="Shops">
          {month.shops.length + quiet.length === 0 ? (
            <Nothing art="receipt" title={`Nothing spent in ${monthName(month.month)}`} />
          ) : (
            <ul className="surface divide-y" data-testid="shops">
              {month.shops.map(({ merchantId, merchantName, amount, purchases }) => (
                <ShopRow
                  key={merchantId}
                  name={merchantName}
                  amount={formatMoney(amount)}
                  note={purchases === 1 ? "1 purchase" : `${purchases} purchases`}
                  budget={current ? budgetFor(spending, merchantId) : undefined}
                  onOpen={() => setEditing({ shop: { id: merchantId, name: merchantName }, budget: budgetFor(spending, merchantId) })}
                />
              ))}
              {quiet.map((budget) => (
                <ShopRow
                  key={budget.merchantId}
                  name={budget.merchantName ?? ""}
                  amount={formatMoney(budget.spent)}
                  note="Nothing yet"
                  budget={budget}
                  onOpen={() => setEditing({ shop: { id: budget.merchantId!, name: budget.merchantName ?? "this shop" }, budget })}
                />
              ))}
            </ul>
          )}
        </Section>
        {current && (
          <Section title="Budget for everything">
            <button
              type="button"
              data-testid="overall-budget"
              onClick={() => setEditing({ shop: null, budget: overall })}
              className="surface pressable focus-visible:ring-ring/50 flex w-full items-center gap-3 py-4 text-left outline-none focus-visible:ring-[3px]"
            >
              <span className="min-w-0 flex-1">
                <span className="flex justify-between gap-3 text-[0.95rem] big-text:flex-col">
                  <span className="font-medium">{overall ? `${formatMoney(overall.amount)} a month` : "Set a monthly budget"}</span>
                  {overall && <span className="tabular">{budgetState(overall).text}</span>}
                </span>
                {overall ? <BudgetBar budget={overall} /> : <span className="text-muted-foreground mt-0.5 block text-sm text-pretty">We tell you when most of it is used. It never stops a payment.</span>}
              </span>
              <ChevronRight className="text-muted-foreground size-5 shrink-0" aria-hidden />
            </button>
          </Section>
        )}
      </div>
      {editing && <BudgetDialog {...editing} currency={currency} onClose={() => setEditing(null)} onChanged={reload} />}
    </div>
  );
}

function BudgetBar({ budget }: { budget: Budget }) {
  const { share, over } = budgetState(budget);
  return (
    <span className="bg-vault mt-2 block h-2 overflow-hidden rounded-full" aria-hidden>
      <span className={cn("block h-full rounded-full", over ? "bg-warning" : "bg-primary")} style={{ width: `${share}%` }} />
    </span>
  );
}

function ShopRow({ name, amount, note, budget, onOpen }: { name: string; amount: string; note: string; budget?: Budget; onOpen: () => void }) {
  return (
    <li>
      <button
        type="button"
        onClick={onOpen}
        className="pressable focus-visible:ring-ring/50 flex w-full items-center gap-3.5 rounded-xl py-3.5 text-left outline-none focus-visible:ring-[3px]"
      >
        <MerchantAvatar name={name} className="size-11" />
        <span className="min-w-0 flex-1">
          <span className="flex justify-between gap-3 text-[0.95rem] big-text:flex-col">
            <span className="min-w-0 truncate font-medium">{name}</span>
            <span className="tabular font-semibold">{amount}</span>
          </span>
          <span className="text-muted-foreground flex justify-between gap-3 text-sm big-text:flex-col">
            <span>{note}</span>
            {budget && <span className="tabular">{`${budgetState(budget).text} of ${formatMoney(budget.amount)}`}</span>}
          </span>
          {budget && <BudgetBar budget={budget} />}
        </span>
        {!budget && (
          <>
            <span className="sr-only">Set a budget</span>
            <Plus className="text-muted-foreground size-4 shrink-0" aria-hidden />
          </>
        )}
      </button>
    </li>
  );
}

function BudgetDialog({ shop, budget, currency, onClose, onChanged }: Editing & { currency: string; onClose: () => void; onChanged: () => void }) {
  const [amount, setAmount] = useState(budget ? formatMoney(budget.amount).replace(/[^\d.]/g, "") : "");
  const move = useWalletMove();

  async function save(amountMinor: string, done: string) {
    const input: SetBudgetInput = { ...(shop && { merchantId: shop.id }), amountMinor, timeZone: timeZone() };
    const result = await move.run(`budget:${JSON.stringify(input)}`, async () => (await graphql<SetBudgetData, { input: SetBudgetInput }>(SET_BUDGET_MUTATION, { input })).answer);
    if (!result) return;
    toast.success(done);
    onClose();
    onChanged();
  }
  function submit(event: React.FormEvent) {
    event.preventDefault();
    const parsed = parseMoney(amount, currency);
    if (!parsed) return move.setError("Enter an amount more than zero, like 25 or 25.50.");
    void save(parsed.amountMinor, "Budget saved");
  }

  return (
    <Dialog open onOpenChange={(open) => !open && !move.busy && onClose()}>
      <DialogContent className="sm:max-w-sm">
        <form onSubmit={submit} noValidate className="grid gap-4">
          <DialogHeader>
            <DialogTitle className="truncate">{shop ? `Budget for ${shop.name}` : "Monthly budget"}</DialogTitle>
            <DialogDescription>
              {shop ? "For each calendar month at this shop." : "For everything you pay shops in a calendar month."} We tell you at 80% and when it is used. It never stops a payment.
            </DialogDescription>
          </DialogHeader>
          <AmountField id="budget-amount" value={amount} onChange={setAmount} currency={currency} />
          <MoveError message={move.error} />
          <DialogFooter className="gap-2">
            {budget && (
              <Button type="button" size="lg" variant="outline" className="sm:flex-1" disabled={move.busy} onClick={() => void save("0", "Budget removed")}>
                Remove
              </Button>
            )}
            <Button type="submit" size="lg" className="sm:flex-1" disabled={move.busy}>
              {move.busy && <Loader2 className="animate-spin" />} Save
            </Button>
          </DialogFooter>
        </form>
      </DialogContent>
    </Dialog>
  );
}
