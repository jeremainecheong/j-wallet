"use client";

import { lazily } from "@/components/app/lazily";
import { Bell, Check, Loader2, MoreHorizontal, Plus } from "@/components/icons";
import { useState } from "react";
import { toast } from "sonner";
import { Coin } from "@/components/brand/Coin";
import { SplitBill } from "@/components/buyer/SplitBill";
import { Button } from "@/components/ui/button";
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuTrigger } from "@/components/ui/dropdown-menu";
import { Skeleton } from "@/components/ui/skeleton";
import { CLOSE_MUTATION, REMIND_MUTATION, type AskAnswerData, type AskShare, type MoneyAsk, type MoneyRequest, type RequestStatus } from "@/graphql/requests";
import type { Wallet } from "@/graphql/wallet";
import { graphql } from "@/lib/graphql";
import { personLabel } from "@/lib/insights";
import { formatMoney, type Money } from "@/lib/money";
import { askProgress, askTitle, sum } from "@/lib/split";
import { cn } from "@/lib/utils";
import { IncomingRequests } from "./IncomingRequests";
import type { RequestDraft } from "./RequestDialog";
import { DidNotLoad, Nothing, Section, Tab, ViewHeader } from "./parts";
import type { Requests } from "./useRequests";

const RequestSuggestion = lazily(() => import("./Suggestion").then((m) => m.RequestSuggestion));

const day = (iso: string) => new Date(iso).toLocaleDateString(undefined, { month: "short", day: "numeric" });

// Everything still open between the buyer and other people, and what came of the rest.
export function RequestsView({
  buyerId,
  requests,
  wallet,
  onRequest,
  onPaid,
  onShort,
  onRetry,
}: {
  // Null for sandbox guests, whose wallet lasts as long as the browser remembers it.
  buyerId: string | null;
  requests: Requests;
  wallet: Wallet;
  onRequest: (draft?: RequestDraft) => void;
  onPaid: (wallet: Wallet, request: MoneyRequest) => void;
  onShort: (request: MoneyRequest) => void;
  onRetry: () => void;
}) {
  const { incoming, asks, failed, hasOlder, loadingMore, more, put } = requests;
  const open = (asks ?? []).filter((ask) => ask.total.currency === wallet.currency).map(askProgress);
  const waiting = open.reduce((count, ask) => count + ask.waiting, 0);
  const split = asks?.find(({ shares }) => shares.length > 1);
  const money = (amounts: Money[]) => <span className="tabular text-foreground font-semibold">{formatMoney({ amountMinor: sum(amounts.map(({ amountMinor }) => BigInt(amountMinor))).toString(), currency: wallet.currency })}</span>;
  return (
    <Tab
      side={
        <>
          <ViewHeader title="Requests" />
          <div className="text-muted-foreground mt-4 space-y-1 text-lg">
            {incoming && incoming.length > 0 && <p>You have {money(incoming.map(({ amount }) => amount))} to pay.</p>}
            {waiting > 0 && (
              <p>
                {waiting === 1 ? "1 person owes" : `${waiting} people owe`} you {money(open.map(({ owed }) => owed))}.
              </p>
            )}
            {incoming?.length === 0 && waiting === 0 && <p>Nobody owes anybody anything.</p>}
          </div>
          <Button size="lg" className="mt-6" onClick={() => onRequest()} data-testid="new-request">
            <Plus /> Request money
          </Button>
          {split && <SplitBill ask={split} className="mt-14 ml-3 -rotate-2 max-lg:hidden" />}
        </>
      }
    >
      {failed && !asks ? (
        <DidNotLoad what="Your requests" onRetry={onRetry} />
      ) : !asks || !incoming ? (
        <Skeleton className="h-96 rounded-[1.25rem]" />
      ) : (
        <>
          {incoming.length > 0 && (
            <Section title="For you to pay">
              <IncomingRequests requests={incoming} wallet={wallet} onPaid={onPaid} onShort={onShort} />
            </Section>
          )}
          {buyerId && waiting > 0 && <RequestSuggestion buyerId={buyerId} />}
          <Section title="You asked for">
            {asks.length === 0 ? (
              <Nothing art="envelope" title="Nothing to collect">
                Ask a friend for their half, or split a payment with a whole table. You see here who has paid.
              </Nothing>
            ) : (
              <div className="divide-y border-t" data-testid="asks">
                {asks.map((ask) => (
                  <AskCard key={ask.id} ask={ask} onChange={put} onAgain={onRequest} />
                ))}
              </div>
            )}
            {hasOlder && (
              <Button variant="outline" size="lg" className="w-full" disabled={loadingMore} onClick={() => void more()}>
                {loadingMore && <Loader2 className="animate-spin" />} Show older
              </Button>
            )}
          </Section>
        </>
      )}
    </Tab>
  );
}

function AskCard({ ask, onChange, onAgain }: { ask: MoneyAsk; onChange: (ask: MoneyAsk) => void; onAgain: (draft: RequestDraft) => void }) {
  const { paid, asked, people, paidPeople, waiting } = askProgress(ask);
  const status =
    people === 0
      ? "Closed"
      : waiting === 0
        ? "All paid"
        : people === 1
          ? "Waiting"
          : `${paidPeople} of ${people} paid`;
  return (
    <details open={waiting > 0} className="group/ask" data-testid="ask">
      <summary className="focus-visible:ring-ring/50 cursor-pointer list-none rounded-xl py-5 outline-none focus-visible:ring-[3px] [&::-webkit-details-marker]:hidden">
        <span className="flex items-baseline justify-between gap-4 text-[1.15rem] font-semibold tracking-tight">
          <span className="min-w-0 truncate">{askTitle(ask)}</span>
          <span className="tabular shrink-0">{formatMoney(people === 0 ? ask.total : asked)}</span>
        </span>
        <span className="text-muted-foreground mt-0.5 flex justify-between gap-4 text-sm">
          <span className="truncate">{[day(ask.createdAt), ask.note && ask.merchantName].filter(Boolean).join(" · ")}</span>
          <span className="tabular shrink-0">{status}</span>
        </span>
        {/* One piece per person, filled as they pay. */}
        {people > 0 && (
          <span className="mt-4 flex gap-1" aria-hidden>
            {Array.from({ length: people }, (_, i) => (
              <span key={i} className={cn("h-2 flex-1 rounded-full transition-colors duration-500", i < paidPeople ? "bg-primary" : "bg-vault")} />
            ))}
          </span>
        )}
      </summary>
      <div className="pb-4">
        <ul className="divide-y">
          {ask.shares.map((share) => (
            <ShareRow key={share.id} ask={ask} share={share} onChange={onChange} onAgain={onAgain} />
          ))}
        </ul>
        {(ask.ownShare.amountMinor !== "0" || people > 1) && (
          <p className="text-muted-foreground flex flex-wrap justify-between gap-x-4 pt-2 text-sm">
            {people > 1 && <span className="tabular">{formatMoney(paid)} collected</span>}
            {ask.ownShare.amountMinor !== "0" && <span className="tabular">You cover {formatMoney(ask.ownShare)}</span>}
          </p>
        )}
      </div>
    </details>
  );
}

const ENDED: Record<Exclude<RequestStatus, "OPEN">, string> = {
  PAID: "Paid",
  SETTLED: "Paid another way",
  DECLINED: "Declined",
  CANCELED: "Taken back",
  EXPIRED: "Ran out",
};

function ShareRow({
  ask,
  share,
  onChange,
  onAgain,
}: {
  ask: MoneyAsk;
  share: AskShare;
  onChange: (ask: MoneyAsk) => void;
  onAgain: (draft: RequestDraft) => void;
}) {
  const [busy, setBusy] = useState(false);
  const [now] = useState(() => Date.now());
  const paid = share.status === "PAID" || share.status === "SETTLED";
  const open = share.status === "OPEN";
  const mayRemind = share.remindFrom !== null && new Date(share.remindFrom).getTime() <= now;

  async function act(mutation: string, input: Record<string, unknown>, done: string) {
    setBusy(true);
    try {
      const { answer } = await graphql<AskAnswerData, { input: Record<string, unknown> }>(mutation, { input });
      if (!answer.ask) return void toast.error(answer.errors[0]?.message ?? "That did not go through.");
      onChange(answer.ask);
      toast.success(done);
    } catch {
      toast.error("Could not reach jwallet. Check your connection and try again.");
    } finally {
      setBusy(false);
    }
  }
  const close = (paidAnotherWay: boolean, done: string) => act(CLOSE_MUTATION, { askId: ask.id, requestId: share.id, paidAnotherWay }, done);
  const again = () =>
    onAgain({
      people: [share.email],
      amount: formatMoney(share.amount).replace(/[^\d.]/g, ""),
      note: ask.note || (ask.merchantName ?? ""),
    });

  return (
    <li className="flex min-h-16 items-center gap-3 py-2.5 big-text:flex-wrap" data-testid="ask-share">
      <span className="relative">
        <Coin name={share.email} className={cn("size-11 text-lg", !paid && !open && "opacity-45")} />
        {paid && (
          <span className="bg-success ring-background absolute -right-1 -bottom-1 grid size-4.5 place-items-center rounded-full text-white ring-2 dark:text-black">
            <Check className="size-3" aria-hidden />
          </span>
        )}
      </span>
      <span className="min-w-0 flex-1 big-text:basis-3/5">
        <span className="block truncate text-[0.95rem] font-medium" title={share.email}>
          {personLabel(share.email, ask.shares.map(({ email }) => email))}
        </span>
        <span className="text-muted-foreground block truncate text-sm">
          <span className="tabular">{formatMoney(share.amount)}</span>
          {" · "}
          {open ? `Until ${day(share.expiresAt)}` : [ENDED[share.status as keyof typeof ENDED], share.resolvedAt && day(share.resolvedAt)].filter(Boolean).join(" ")}
        </span>
      </span>
      {open && (
        <>
          <Button
            variant="outline"
            size="sm"
            disabled={busy || !mayRemind}
            title={mayRemind ? undefined : share.remindFrom ? `You can remind them from ${day(share.remindFrom)}` : "You sent all three reminders"}
            onClick={() => void act(REMIND_MUTATION, { id: share.id }, `Reminded ${share.email}`)}
          >
            {busy ? <Loader2 className="animate-spin" /> : <Bell />} {mayRemind ? "Remind" : "Asked"}
          </Button>
          <DropdownMenu>
            <DropdownMenuTrigger asChild>
              <Button variant="ghost" size="icon" className="-mr-2" disabled={busy} aria-label={`More for ${share.email}`}>
                <MoreHorizontal />
              </Button>
            </DropdownMenuTrigger>
            <DropdownMenuContent align="end">
              <DropdownMenuItem onSelect={() => void close(true, "Marked as paid another way")}>They paid me another way</DropdownMenuItem>
              <DropdownMenuItem onSelect={() => void close(false, "Request taken back")}>Take it back</DropdownMenuItem>
            </DropdownMenuContent>
          </DropdownMenu>
        </>
      )}
      {(share.status === "EXPIRED" || share.status === "DECLINED") && (
        <Button variant="outline" size="sm" onClick={again}>
          Ask again
        </Button>
      )}
    </li>
  );
}
