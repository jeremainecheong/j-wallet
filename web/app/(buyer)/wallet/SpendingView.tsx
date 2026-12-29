"use client";

// What went to shops, month by month, and the budgets that keep count.
import { ArtIcon } from "@/components/art-icons";
import { ChevronRight, Loader2, Plus, RefreshCw } from "@/components/icons";
import { useCallback, useEffect, useState } from "react";
import { toast } from "sonner";
import { MerchantAvatar } from "@/components/buyer/MerchantAvatar";
import { RollingMoney } from "@/components/motion/RollingMoney";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Skeleton } from "@/components/ui/skeleton";
import { SET_BUDGET_MUTATION, SPENDING_QUERY, type Budget, type SetBudgetData, type SetBudgetInput, type Spending, type SpendingData, type SpendingVariables } from "@/graphql/spending";
import { graphql } from "@/lib/graphql";
import { formatMoney, parseMoney } from "@/lib/money";
import { budgetFor, budgetState, comparison, heights, monthName, monthShort } from "@/lib/spending";
import { cn } from "@/lib/utils";
import { AmountField, MoveError, Section, ViewHeader } from "./parts";
import { useWalletMove } from "./useWalletMove";
import { timeZone } from "./WhenField";

// Null shop: the budget on everything.
type Editing = { shop: { id: string; name: string } | null; budget: Budget | undefined };

export function SpendingView({ currency, version }: { currency: string; version: number }) {
  const [spending, setSpending] = useState<Spending | null>(null);
  const [failed, setFailed] = useState(false);
  const [again, setAgain] = useState(0);
  const [picked, setPicked] = useState<number | null>(null);
  const [editing, setEditing] = useState<Editing | null>(null);
  const reload = useCallback(() => setAgain((n) => n + 1), []);

  useEffect(() => {
    const controller = new AbortController();
    graphql<SpendingData, SpendingVariables>(SPENDING_QUERY, { currency, timeZone: timeZone() }, { signal: controller.signal })
      .then(({ viewer }) => {
        setSpending(viewer?.wallet.spending ?? null);
        setFailed(false);
      })
      .catch(() => !controller.signal.aborted && setFailed(true));
    return () => controller.abort();
  }, [currency, version, again]);

  if (!spending) {
    if (!failed) return <Skeleton className="h-96 rounded-3xl" />;
    return (
      <div className="surface flex flex-col items-center gap-4 px-6 py-10 text-center" role="alert">
        <p className="text-muted-foreground text-sm">Your spending did not load.</p>
        <Button variant="outline" onClick={reload}>
          <RefreshCw /> Try again
        </Button>
      </div>
    );
  }

  const { months, budgets } = spending;
  const index = picked ?? months.length - 1;
  const month = months[index];
  const current = index === months.length - 1;
  const overall = budgetFor(spending, null);
  const bars = heights(months);
  const compared = comparison(months, index);
  // Budgets at shops not visited yet this month.
  const quiet = current ? budgets.filter(({ merchantId }) => merchantId && !month.shops.some((shop) => shop.merchantId === merchantId)) : [];
  return (
    <div className="space-y-7">
      <ViewHeader title="Spending" note="What you paid shops, less what they gave back." />
      <section className="surface p-5" aria-label="By month">
        <p className="text-muted-foreground text-sm">{current ? `${monthName(month.month)} so far` : monthName(month.month)}</p>
        <RollingMoney amount={month.amount} testId="month-total" className="mt-1.5 text-[2.6rem] leading-none font-semibold tracking-tight" />
        <p className="text-muted-foreground mt-2 min-h-5 text-sm">{compared}</p>
        <div className="mt-5 grid grid-cols-6 gap-2">
          {months.map(({ month: name, amount }, i) => (
            <button
              key={name}
              type="button"
              aria-pressed={i === index}
              onClick={() => setPicked(i)}
              className="focus-visible:ring-ring/50 group flex flex-col items-center gap-2 rounded-xl outline-none focus-visible:ring-[3px]"
            >
              <span className="bg-foreground/5 relative h-28 w-full overflow-hidden rounded-xl">
                <span
                  className={cn("bar-in absolute inset-0 rounded-xl transition-colors duration-200", i === index ? "bg-foreground" : "bg-foreground/30 group-hover:bg-foreground/50")}
                  style={{ "--fill": `${100 - bars[i]}%`, "--i": i } as React.CSSProperties}
                />
              </span>
              <span className={cn("text-xs", i === index ? "font-semibold" : "text-muted-foreground")}>{monthShort(name)}</span>
              <span className="sr-only">{formatMoney(amount)}</span>
            </button>
          ))}
        </div>
      </section>
      {current && (
        <button
          type="button"
          data-testid="overall-budget"
          onClick={() => setEditing({ shop: null, budget: overall })}
          className="surface pressable hover:bg-accent/40 focus-visible:ring-ring/50 flex w-full items-center gap-3 p-4 text-left text-sm outline-none focus-visible:ring-[3px]"
        >
          <span className="min-w-0 flex-1">
            <span className="flex justify-between gap-3 big-text:flex-col">
              <span className="font-medium">{overall ? `${formatMoney(overall.amount)} a month` : "Set a monthly budget"}</span>
              {overall && <span className="tabular">{budgetState(overall).text}</span>}
            </span>
            {overall ? <BudgetBar budget={overall} /> : <span className="text-muted-foreground block text-pretty">We tell you when most of it is used. It never stops a payment.</span>}
          </span>
          <ChevronRight className="text-muted-foreground size-5 shrink-0" aria-hidden />
        </button>
      )}
      <Section title="Shops">
        {month.shops.length + quiet.length === 0 ? (
          <div className="surface flex flex-col items-center px-6 py-8 text-center">
            <ArtIcon name="receipt" className="mb-3 size-28" />
            <p className="font-medium">Nothing spent in {monthName(month.month)}</p>
          </div>
        ) : (
          <ul className="surface divide-y px-4" data-testid="shops">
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
      {editing && <BudgetDialog {...editing} currency={currency} onClose={() => setEditing(null)} onChanged={reload} />}
    </div>
  );
}

function BudgetBar({ budget }: { budget: Budget }) {
  const { share, over } = budgetState(budget);
  return (
    <span className="bg-foreground/8 mt-2 block h-1.5 overflow-hidden rounded-full" aria-hidden>
      <span className={cn("block h-full rounded-full", over ? "bg-warning" : "bg-foreground")} style={{ width: `${share}%` }} />
    </span>
  );
}

function ShopRow({ name, amount, note, budget, onOpen }: { name: string; amount: string; note: string; budget?: Budget; onOpen: () => void }) {
  return (
    <li>
      <button
        type="button"
        onClick={onOpen}
        className="pressable focus-visible:ring-ring/50 flex w-full items-center gap-3 rounded-xl py-3.5 text-left text-sm outline-none focus-visible:ring-[3px]"
      >
        <MerchantAvatar name={name} />
        <span className="min-w-0 flex-1">
          <span className="flex justify-between gap-3 big-text:flex-col">
            <span className="min-w-0 truncate font-medium">{name}</span>
            <span className="tabular font-semibold">{amount}</span>
          </span>
          <span className="text-muted-foreground flex justify-between gap-3 big-text:flex-col">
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
