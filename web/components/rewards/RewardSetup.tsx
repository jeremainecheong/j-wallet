"use client";

import { useId, useState } from "react";
import { saveRewards, stopRewards } from "@/app/(merchant)/dashboard/rewards/actions";
import { Form } from "@/components/Form";
import { ShopMark } from "@/components/brand/ShopMark";
import { Loader2 } from "@/components/icons";
import { FormError, useDialogState } from "@/components/merchant/formState";
import { useToastAction } from "@/components/team/useToastAction";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle, DialogTrigger } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { shortMoney } from "@/lib/billing/plans";
import type { Rates } from "@/lib/billing/types";
import { asBuyersSee, type Program, type Terms } from "@/lib/merchant/rewards";
import { parseMoney } from "@/lib/money";
import { mostReward, offerText, ordinal, percentText, roundCost } from "@/lib/rewards";
import { cn } from "@/lib/utils";
import { shopColours } from "./ShopPanel";
import { StampCard } from "./StampCard";

type Shared = { shop: string; rates: Rates; usual: number; canManage: boolean };

const TITLE = "font-display text-[2.1rem] leading-[1.06] text-balance md:text-[2.75rem]";
const BESIDE = "grid grid-cols-1 gap-x-18 gap-y-10 lg:grid-cols-[minmax(0,26.25rem)_minmax(0,1fr)]";

const EVERY = [5, 6, 8, 10, 12];
const PERCENT = [200, 300, 500, 1000];
const MONTHS = [3, 6, 12];
const monthsText = (n: number) => (n === 1 ? "1 month" : `${n} months`);

// What is running now, as customers see it, with the way to change or stop it.
export function CurrentReward({ program, ...shared }: Shared & { program: Program }) {
  const [changing, setChanging] = useState(false);
  if (changing) return <SetUpReward {...shared} currency={program.currency} program={program} onCancel={() => setChanging(false)} />;
  return (
    <section aria-labelledby="reward-now" className={cn(BESIDE, "pt-2")}>
      <Preview terms={program} shop={shared.shop} />
      <div>
        <h2 id="reward-now" className={TITLE}>
          {offerText(asBuyersSee(program))}
        </h2>
        <p className="text-muted-foreground mt-4 max-w-md text-pretty">{smallPrint(program)}</p>
        {shared.canManage ? (
          <div className="mt-6 flex flex-wrap gap-2">
            <Button size="lg" variant="outline" onClick={() => setChanging(true)}>
              Change it
            </Button>
            <StopDialog />
          </div>
        ) : (
          <p className="text-muted-foreground mt-6 text-sm">An owner or admin can change this.</p>
        )}
        <div className="mt-10">
          <Cost terms={program} rates={shared.rates} usual={shared.usual} />
        </div>
      </div>
    </section>
  );
}

function smallPrint({ kind, min_purchase, expiry_months, currency }: Terms): string {
  const from = min_purchase > 0 ? `Purchases from ${shortMoney({ amount_minor: min_purchase, currency })} count` : "Every purchase counts";
  return `${from}, by card or from a balance. ${kind === "stamps" ? "Stamps and rewards end" : "It ends"} ${monthsText(expiry_months)} after someone's last visit.`;
}

export function SetUpReward({
  shop,
  rates,
  usual,
  canManage,
  currency,
  program,
  again = false,
  onCancel,
}: Shared & { currency: string; program?: Program; again?: boolean; onCancel?: () => void }) {
  const inUnits = (minor: number) => (minor / 100).toFixed(2).replace(/\.00$/, "");
  const [kind, setKind] = useState<Terms["kind"]>(program?.kind ?? "stamps");
  const [every, setEvery] = useState(program?.every ?? 10);
  const [reward, setReward] = useState(inUnits(program?.reward_amount ?? usual));
  const [percent, setPercent] = useState(program?.percent_bps ?? 500);
  // A little under the usual sale, so the usual one always counts.
  const [least, setLeast] = useState(inUnits(program ? program.min_purchase : Math.max(100, Math.floor((usual * 0.6) / 100) * 100)));
  const [months, setMonths] = useState(program?.expiry_months ?? 6);
  const [state, action, pending] = useToastAction(saveRewards, program ? "Your new reward is live" : "Rewards are on");
  const ids = { reward: useId(), least: useId(), problem: useId() };

  const minor = (typed: string) => (/^0*(\.0*)?$/.test(typed.trim()) ? 0 : Number(parseMoney(typed, currency)?.amountMinor ?? NaN));
  const stamps = kind === "stamps";
  const terms: Terms = {
    kind,
    currency,
    every: stamps ? every : null,
    reward_amount: stamps ? minor(reward) : null,
    percent_bps: stamps ? null : percent,
    min_purchase: minor(least),
    expiry_months: months,
  };
  const problem = problemWith(terms);
  const shown: Terms = { ...terms, reward_amount: terms.reward_amount || (stamps ? usual : null), min_purchase: terms.min_purchase || 0 };

  return (
    <section aria-labelledby="reward-setup" className={cn(BESIDE, "pt-2")}>
      <h2 id="reward-setup" className={cn(TITLE, "lg:col-start-2")}>
        {program ? "Change your reward" : again ? "Start rewards again" : "Set up your reward"}
      </h2>
      {/* The card changes with every answer, so it stays in sight beside them. */}
      <div className="min-w-0 max-lg:contents lg:sticky lg:top-8 lg:col-start-1 lg:row-span-2 lg:row-start-1 lg:self-start">
        <div className="max-lg:order-1">
          <Preview terms={shown} shop={shop} />
        </div>
        {!problem && (
          <div className="max-lg:order-3 lg:mt-10">
            <Cost terms={terms} rates={rates} usual={usual} />
          </div>
        )}
      </div>
      <Form action={action} className="min-w-0 max-lg:order-2">
        <fieldset disabled={!canManage || pending} className="grid gap-8">
          <Choice
            legend="What do regulars get?"
            wide
            value={kind}
            onChange={setKind}
            options={[
              ["stamps", "A free visit", "Like a paper stamp card"],
              ["cashback", "Money back", "To spend at your shop"],
            ]}
          />
          {stamps ? (
            <>
              <Choice legend="Which visit is on you?" value={every} onChange={setEvery} options={EVERY.map((n) => [n, ordinal(n)])} label={ordinal} />
              <Amount id={ids.reward} label="Worth up to" value={reward} onChange={setReward} currency={currency} problem={problem && ids.problem} />
            </>
          ) : (
            <Choice legend="How much comes back?" value={percent} onChange={setPercent} options={PERCENT.map((bps) => [bps, percentText(bps)])} label={percentText} />
          )}
          <Amount
            id={ids.least}
            label="Purchases count from"
            value={least}
            onChange={setLeast}
            currency={currency}
            problem={problem && ids.problem}
          />
          <Choice legend="Ends after this long without a visit" value={months} onChange={setMonths} options={MONTHS.map((n) => [n, monthsText(n)])} label={monthsText} />
        </fieldset>
        {problem && (
          <p id={ids.problem} role="status" className="text-destructive mt-5 text-sm">
            {problem}
          </p>
        )}
        {program && <p className="text-muted-foreground mt-5 text-sm">Customers keep the stamps and money they have. The new terms apply from their next purchase.</p>}
        {Object.entries(terms).map(([name, value]) => (
          <input key={name} type="hidden" name={name} value={value ?? ""} />
        ))}
        <div className="mt-8 grid gap-3">
          <FormError state={state} />
          {canManage ? (
            <div className="flex flex-wrap gap-2">
              <Button type="submit" size="lg" disabled={pending || problem !== null}>
                {pending && <Loader2 className="animate-spin" />}
                {program ? "Save the new reward" : "Start rewards"}
              </Button>
              {onCancel && (
                <Button type="button" size="lg" variant="ghost" onClick={onCancel} disabled={pending}>
                  Keep the old one
                </Button>
              )}
            </div>
          ) : (
            <p className="text-muted-foreground text-sm">An owner or admin can turn this on.</p>
          )}
        </div>
      </Form>
    </section>
  );
}

function problemWith({ kind, currency, every, reward_amount, min_purchase }: Terms): string | null {
  if (Number.isNaN(min_purchase)) return "Enter the smallest purchase as an amount, such as 5 or 5.50.";
  if (min_purchase > 100_000) return "The smallest purchase can be at most 1,000.";
  if (kind === "cashback") return null;
  if (!reward_amount) return "Enter what the free visit is worth, such as 6 or 6.50.";
  if (reward_amount > 50_000) return "A free visit can be worth at most 500.";
  const most = mostReward(every ?? 0, min_purchase);
  if (reward_amount > most) {
    return min_purchase === 0
      ? "Set the smallest purchase that counts, so a card cannot be filled with tiny ones."
      : `Someone could fill this card for ${shortMoney({ amount_minor: most, currency })}. Make purchases count from a higher amount, or the free visit worth less.`;
  }
  return null;
}

function Choice<T extends string | number>({
  legend,
  options,
  value,
  onChange,
  label = String,
  wide = false,
}: {
  legend: string;
  options: [value: T, label: string, note?: string][];
  value: T;
  onChange: (value: T) => void;
  /** Names a value that is not among the options, set some other way. */
  label?: (value: T) => string;
  wide?: boolean;
}) {
  const name = useId();
  const all = options.some(([option]) => option === value) ? options : [...options, [value, label(value)] as [T, string]];
  return (
    <fieldset>
      <legend className="mb-3 font-medium">{legend}</legend>
      <div className={cn("flex flex-wrap gap-2", wide && "grid sm:grid-cols-2")}>
        {all.map(([option, text, note]) => (
          <label
            key={option}
            className={cn(
              "border-input has-[:checked]:border-primary has-[:checked]:bg-accent has-[:focus-visible]:ring-ring/50 hover:bg-muted/60 pressable flex min-h-12 cursor-pointer flex-col justify-center rounded-[0.875rem] border px-5 font-medium transition-[box-shadow,background] has-[:checked]:shadow-[inset_0_0_0_1px_var(--primary)] has-[:disabled]:cursor-not-allowed has-[:disabled]:opacity-60 has-[:focus-visible]:ring-[3px]",
              wide && "min-h-18 text-[1.05rem] font-semibold",
            )}
          >
            <input type="radio" name={name} className="sr-only" checked={option === value} onChange={() => onChange(option)} />
            {text}
            {note && <span className="text-muted-foreground block text-sm font-normal">{note}</span>}
          </label>
        ))}
      </div>
    </fieldset>
  );
}

function Amount({ id, label, value, onChange, currency, problem }: { id: string; label: string; value: string; onChange: (value: string) => void; currency: string; problem: string | null }) {
  return (
    <div className="grid gap-2">
      <Label htmlFor={id}>{label}</Label>
      <div className="flex items-center gap-2">
        <Input
          id={id}
          value={value}
          onChange={(event) => onChange(event.target.value)}
          inputMode="decimal"
          autoComplete="off"
          aria-describedby={problem ?? undefined}
          className="tabular w-32"
        />
        <span className="text-muted-foreground text-sm">{currency}</span>
      </div>
    </div>
  );
}

// The card as it sits in a customer's wallet, in the shop's colours and part way there.
function Preview({ terms, shop }: { terms: Terms; shop: string }) {
  const program = asBuyersSee(terms);
  const every = program.every;
  return (
    <figure className="m-0 mx-auto w-full max-w-[26.25rem]" data-testid="reward-preview">
      <div className="flex min-h-[16.5rem] flex-col rounded-[1.5rem] p-6 shadow-[0_28px_48px_-32px_#1f2e4a8c] sm:p-7" style={shopColours(shop)}>
        <div className="flex items-center gap-3.5">
          <ShopMark name={shop} className="size-12 text-xl" />
          <div className="min-w-0">
            <p className="truncate text-[1.05rem] font-semibold tracking-tight">{shop}</p>
            <p className="text-sm text-pretty">{offerText(program)}</p>
          </div>
        </div>
        {every ? (
          <StampCard key={every} name={shop} every={every} stamps={Math.floor((every - 1) * 0.7)} next size="large" className="mt-auto pt-7" />
        ) : (
          <p className="mt-auto pt-10">
            <span className="tabular block text-[4rem] leading-none font-[650] tracking-[-0.045em]">
              {shortMoney({ amount_minor: Math.floor((2_000 * (terms.percent_bps ?? 0)) / 10_000), currency: terms.currency })}
            </span>
            <span className="mt-2 block">back on a {shortMoney({ amount_minor: 2_000, currency: terms.currency })} purchase</span>
          </p>
        )}
      </div>
      <figcaption className="text-muted-foreground mt-4 text-center text-sm">How it looks in your customer&apos;s wallet and at checkout</figcaption>
    </figure>
  );
}

// The honest sum: what is given away, whichever way they pay.
function Cost({ terms, rates, usual }: { terms: Terms; rates: Rates; usual: number }) {
  const sale = Math.max(usual, terms.min_purchase);
  const { visits, sales, given, saved } = roundCost(asBuyersSee(terms), sale, rates);
  const show = (amount_minor: number) => shortMoney({ amount_minor, currency: terms.currency });
  const net = given - saved;
  return (
    <section aria-labelledby="reward-cost" data-testid="reward-cost">
      <h3 id="reward-cost" className="text-[1.05rem] font-semibold tracking-tight">
        What {visits} visits of {show(sale)} cost you
      </h3>
      <dl className="mt-3 divide-y border-y">
        <Line label="When they pay by card" value={show(given)} strong />
        <Line label="Share of those sales" value={`${((given / sales) * 100).toFixed(1)}%`} />
        <Line label={net > 0 ? "When they pay from their balance" : "From their balance, you are ahead by"} value={show(Math.abs(net))} />
      </dl>
      <p className="text-muted-foreground mt-3 max-w-lg text-sm text-pretty">
        It costs you once somebody has earned it, never before. A refund or a disputed card takes it back. A balance is cheaper because you pay {show(saved)} less in fees.
      </p>
    </section>
  );
}

function Line({ label, value, strong = false }: { label: string; value: string; strong?: boolean }) {
  return (
    <div className={cn("flex justify-between gap-4 py-3", strong && "font-semibold")}>
      <dt className={strong ? undefined : "text-muted-foreground"}>{label}</dt>
      <dd className="tabular">{value}</dd>
    </div>
  );
}

function StopDialog() {
  const [state, action, pending] = useToastAction(stopRewards, "Rewards are off");
  const dialog = useDialogState(state, pending);
  return (
    <Dialog open={dialog.open} onOpenChange={dialog.onOpenChange}>
      <DialogTrigger asChild>
        <Button variant="ghost">Stop rewards</Button>
      </DialogTrigger>
      <DialogContent className="sm:max-w-md">
        <Form action={action} className="grid gap-5">
          <DialogHeader>
            <DialogTitle>Stop rewards?</DialogTitle>
            <DialogDescription>
              Nobody earns anything new from now on. Customers can still spend what they have earned, and what they do not use in time comes back to you.
            </DialogDescription>
          </DialogHeader>
          <FormError state={dialog.shown} />
          <DialogFooter>
            <Button type="submit" disabled={pending}>
              {pending && <Loader2 className="animate-spin" />}
              Stop rewards
            </Button>
          </DialogFooter>
        </Form>
      </DialogContent>
    </Dialog>
  );
}
