"use client";

import { ArtIcon } from "@/components/art-icons";
import { Bell, Check, Loader2, MoreHorizontal, Plus, RefreshCw } from "@/components/icons";
import dynamic from "next/dynamic";
import { useState } from "react";
import { toast } from "sonner";
import { Coin } from "@/components/brand/Coin";
import { Button } from "@/components/ui/button";
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuTrigger } from "@/components/ui/dropdown-menu";
import { Skeleton } from "@/components/ui/skeleton";
import { CLOSE_MUTATION, REMIND_MUTATION, type AskAnswerData, type AskShare, type MoneyAsk, type MoneyRequest, type RequestStatus } from "@/graphql/requests";
import type { Wallet } from "@/graphql/wallet";
import { graphql } from "@/lib/graphql";
import { formatMoney } from "@/lib/money";
import { askProgress, askTitle } from "@/lib/split";
import { cn } from "@/lib/utils";
import { IncomingRequests } from "./IncomingRequests";
import type { RequestDraft } from "./RequestDialog";
import { Section, ViewHeader } from "./parts";
import type { Requests } from "./useRequests";

const RequestSuggestion = dynamic(() => import("./Suggestion").then((m) => m.RequestSuggestion), { ssr: false });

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
  return (
    <div className="space-y-7">
      <div className="flex items-end justify-between gap-4 pr-1 big-text:flex-wrap">
        <ViewHeader title="Requests" note="Who owes whom, and who has paid." />
        <Button onClick={() => onRequest()} data-testid="new-request">
          <Plus /> New
        </Button>
      </div>
      {failed && !asks ? (
        <div className="surface flex flex-col items-center gap-4 px-6 py-10 text-center" role="alert">
          <p className="text-muted-foreground text-sm">Your requests did not load.</p>
          <Button variant="outline" onClick={onRetry}>
            <RefreshCw /> Try again
          </Button>
        </div>
      ) : !asks || !incoming ? (
        <Skeleton className="h-96 rounded-3xl" />
      ) : (
        <>
          {incoming.length > 0 && (
            <Section title="For you to pay">
              <IncomingRequests requests={incoming} wallet={wallet} onPaid={onPaid} onShort={onShort} />
            </Section>
          )}
          {buyerId && asks.some((ask) => askProgress(ask).waiting > 0) && <RequestSuggestion buyerId={buyerId} />}
          <Section title="You asked for">
            {asks.length === 0 ? (
              <div className="surface flex flex-col items-center px-6 py-8 text-center">
                <ArtIcon name="receipt" className="mb-3 size-28" />
                <p className="font-medium">Nothing to collect</p>
                <p className="text-muted-foreground mt-1 max-w-xs text-sm">
                  Ask a friend for their half, or split a payment with a whole table. You see here who has paid.
                </p>
                <Button className="mt-5" onClick={() => onRequest()}>
                  Request money
                </Button>
              </div>
            ) : (
              <div className="space-y-3" data-testid="asks">
                {asks.map((ask) => (
                  <AskCard key={ask.id} ask={ask} onChange={put} onAgain={onRequest} />
                ))}
              </div>
            )}
            {hasOlder && (
              <Button variant="outline" className="w-full" disabled={loadingMore} onClick={() => void more()}>
                {loadingMore && <Loader2 className="animate-spin" />} Show older
              </Button>
            )}
          </Section>
        </>
      )}
    </div>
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
    <details open={waiting > 0} className="surface group/ask" data-testid="ask">
      <summary className="focus-visible:ring-ring/50 cursor-pointer list-none rounded-3xl p-4 outline-none focus-visible:ring-[3px] [&::-webkit-details-marker]:hidden">
        <span className="flex items-baseline justify-between gap-4">
          <span className="min-w-0 truncate font-medium">{askTitle(ask)}</span>
          <span className="tabular shrink-0 font-semibold">{formatMoney(people === 0 ? ask.total : asked)}</span>
        </span>
        <span className="text-muted-foreground mt-0.5 flex justify-between gap-4 text-sm">
          <span className="truncate">{[day(ask.createdAt), ask.note && ask.merchantName].filter(Boolean).join(" · ")}</span>
          <span className="tabular shrink-0">{status}</span>
        </span>
        {/* One piece per person, filled as they pay. */}
        {people > 0 && (
          <span className="mt-3 flex gap-1" aria-hidden>
            {Array.from({ length: people }, (_, i) => (
              <span key={i} className={cn("h-1.5 flex-1 rounded-full transition-colors duration-500", i < paidPeople ? "bg-foreground" : "bg-foreground/12")} />
            ))}
          </span>
        )}
      </summary>
      <div className="px-4 pb-2">
        <ul className="divide-y border-t">
          {ask.shares.map((share) => (
            <ShareRow key={share.id} ask={ask} share={share} onChange={onChange} onAgain={onAgain} />
          ))}
        </ul>
        {(ask.ownShare.amountMinor !== "0" || people > 1) && (
          <p className="text-muted-foreground flex flex-wrap justify-between gap-x-4 border-t py-3 text-sm">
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
        <Coin name={share.email} className={cn("size-9 text-sm", !paid && !open && "opacity-45")} />
        {paid && (
          <span className="bg-success ring-card absolute -right-1 -bottom-1 grid size-4.5 place-items-center rounded-full text-white ring-2 dark:text-black">
            <Check className="size-3" aria-hidden />
          </span>
        )}
      </span>
      <span className="min-w-0 flex-1 big-text:basis-3/5">
        <span className="block truncate text-sm font-medium" title={share.email}>
          {share.email}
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
