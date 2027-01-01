"use client";

import { ChevronRight, Loader2 } from "@/components/icons";
import Link from "next/link";
import { toast } from "sonner";
import { Coin } from "@/components/brand/Coin";
import { post } from "@/components/motion/post";
import { Button } from "@/components/ui/button";
import { PAY_REQUEST_MUTATION, type MoneyRequest, type PayRequestData } from "@/graphql/requests";
import type { Wallet } from "@/graphql/wallet";
import { graphql } from "@/lib/graphql";
import { personLabel } from "@/lib/insights";
import { covers, formatMoney } from "@/lib/money";
import { askTitle } from "@/lib/split";
import { cn } from "@/lib/utils";
import { useWalletMove } from "./useWalletMove";

// Pays a request. The key follows the request, so tapping again after a lost answer cannot pay twice.
export function usePayRequest(onPaid: (wallet: Wallet, request: MoneyRequest) => void) {
  const move = useWalletMove();
  async function pay(request: MoneyRequest) {
    const result = await move.run(`pay:${request.id}`, async (idempotencyKey) => {
      const variables = { input: { id: request.id, idempotencyKey } };
      return (await graphql<PayRequestData, typeof variables>(PAY_REQUEST_MUTATION, variables)).payMoneyRequest;
    });
    if (!result?.wallet) return;
    toast.success(`Paid ${personLabel(request.requesterEmail, [])} ${formatMoney(request.amount)}`);
    post({ slip: formatMoney(request.amount), to: request.requesterEmail });
    onPaid(result.wallet, result.request ?? { ...request, status: "PAID" });
  }
  return { ...move, pay };
}

// What people wait for from the buyer. Someone they paid before is one tap away; a first request is opened and read first.
export function IncomingRequests({
  requests,
  wallet,
  onPaid,
  onShort,
}: {
  requests: MoneyRequest[];
  wallet: Wallet;
  onPaid: (wallet: Wallet, request: MoneyRequest) => void;
  onShort: (request: MoneyRequest) => void;
}) {
  return (
    <ul className="surface divide-y" data-testid="incoming-requests">
      {requests.map((request) => (
        <IncomingRow key={request.id} request={request} wallet={wallet} onPaid={onPaid} onShort={onShort} />
      ))}
    </ul>
  );
}

function IncomingRow({
  request,
  wallet,
  onPaid,
  onShort,
}: {
  request: MoneyRequest;
  wallet: Wallet;
  onPaid: (wallet: Wallet, request: MoneyRequest) => void;
  onShort: (request: MoneyRequest) => void;
}) {
  const { busy, error, pay } = usePayRequest(onPaid);
  const at = request.requesterEmail.lastIndexOf("@");
  const amount = formatMoney(request.amount);
  return (
    <li className="py-3">
      <div className="flex items-center justify-end gap-3 big-text:flex-wrap">
        <Link
          href={`/requests/${request.id}`}
          className="pressable hover:bg-primary/4 focus-visible:ring-ring/50 -my-1.5 -ml-2.5 flex min-w-0 flex-1 items-center gap-3 rounded-2xl big-text:basis-full px-2.5 py-2 outline-none focus-visible:ring-[3px]"
        >
          <Coin name={request.requesterEmail} className="size-11 text-lg" />
          <span className="min-w-0 flex-1">
            <span className="block truncate text-[0.95rem] font-medium">{askTitle(request)}</span>
            {/* A stranger's whole address, never cut short: its end is what gives a false one away. */}
            <span className={cn("text-muted-foreground block text-sm", request.known ? "truncate" : "wrap-anywhere")} title={request.requesterEmail}>
              {request.known ? (
                personLabel(request.requesterEmail, [])
              ) : (
                <>
                  {request.requesterEmail.slice(0, at)}
                  <wbr />
                  {request.requesterEmail.slice(at)}
                </>
              )}
            </span>
          </span>
        </Link>
        {request.known ? (
          <Button
            size="lg"
            className="tabular"
            disabled={busy}
            onClick={() => (covers(wallet.available, request.amount) ? void pay(request) : onShort(request))}
          >
            {busy && <Loader2 className="animate-spin" />}
            Pay {amount}
          </Button>
        ) : (
          <Button asChild variant="outline" size="lg" className="tabular">
            <Link href={`/requests/${request.id}`}>
              {amount} <ChevronRight />
              <span className="sr-only">Review</span>
            </Link>
          </Button>
        )}
      </div>
      {error && (
        <p role="alert" className="text-destructive pt-2 text-sm">
          {error}
        </p>
      )}
    </li>
  );
}
