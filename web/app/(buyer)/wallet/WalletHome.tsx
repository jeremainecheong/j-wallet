"use client";

import {
  ArrowDownLeft,
  ArrowUpRight,
  Check,
  Copy,
  CreditCard,
  LogOut,
  Plus,
  RefreshCw,
  Send,
  ShoppingBag,
} from "lucide-react";
import { useCallback, useEffect, useState } from "react";
import { toast } from "sonner";
import { SignInCard } from "@/components/buyer/SignInCard";
import { VerifyCallout } from "@/components/identity/VerifyCallout";
import { SavedCardsPanel } from "@/components/buyer/SavedCardsPanel";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import {
  Card,
  CardAction,
  CardContent,
  CardDescription,
  CardHeader,
  CardTitle,
} from "@/components/ui/card";
import { Skeleton } from "@/components/ui/skeleton";
import { WALLET_QUERY, type Wallet, type WalletData } from "@/graphql/wallet";
import { clearBuyerToken } from "@/lib/buyerSession";
import { GraphQLRequestError, graphql } from "@/lib/graphql";
import { formatMoney } from "@/lib/money";
import { readActivity, type Activity } from "@/lib/walletActivity";
import { AddFundsDialog, SendMoneyDialog } from "./WalletDialogs";
import { TopUpDialog } from "./TopUpDialog";

type State =
  | { kind: "loading" }
  | { kind: "signedOut" }
  | { kind: "failed"; message: string }
  | { kind: "ready"; buyerId: string; email: string | null; wallet: Wallet };

export function WalletHome() {
  const [state, setState] = useState<State>({ kind: "loading" });
  const [activity, setActivity] = useState<Activity[]>([]);
  const [refreshing, setRefreshing] = useState(false);

  const [version, setVersion] = useState(0);
  const reload = useCallback(() => setVersion((v) => v + 1), []);

  useEffect(() => {
    const controller = new AbortController();
    graphql<WalletData, { currency: string }>(
      WALLET_QUERY,
      { currency: "USD" },
      { signal: controller.signal },
    )
      .then(({ viewer }) => {
        if (!viewer) return setState({ kind: "signedOut" });
        setState({
          kind: "ready",
          buyerId: viewer.id,
          email: viewer.email,
          wallet: viewer.wallet,
        });
        setActivity(readActivity(viewer.id));
      })
      .catch((error: unknown) => {
        if (controller.signal.aborted) return;
        if (
          error instanceof GraphQLRequestError &&
          error.code === "UNAUTHENTICATED"
        ) {
          clearBuyerToken();
          return setState({ kind: "signedOut" });
        }
        setState({
          kind: "failed",
          message:
            error instanceof Error ? error.message : "Something went wrong.",
        });
      })
      .finally(() => setRefreshing(false));
    return () => controller.abort();
  }, [version]);

  if (state.kind === "loading") return <WalletSkeleton />;
  if (state.kind === "signedOut") {
    return (
      <div className="mx-auto max-w-md">
        <SignInCard title="Sign in to your wallet" onSignedIn={reload} />
      </div>
    );
  }
  if (state.kind === "failed") {
    return (
      <Alert variant="destructive" className="mx-auto max-w-md">
        <AlertTitle>Could not load your wallet</AlertTitle>
        <AlertDescription>
          {state.message}
          <Button variant="outline" size="sm" className="mt-3" onClick={reload}>
            <RefreshCw /> Try again
          </Button>
        </AlertDescription>
      </Alert>
    );
  }

  const { buyerId, email, wallet } = state;
  const updated = (next: Wallet, entries: Activity[]) => {
    setState({ kind: "ready", buyerId, email, wallet: next });
    setActivity(entries);
  };

  return (
    <div className="grid gap-6 lg:grid-cols-[minmax(0,1fr)_20rem]">
      <div className="min-w-0 space-y-6">
        <Card className="from-primary to-primary/80 text-primary-foreground overflow-hidden border-0 bg-gradient-to-br">
          <CardHeader>
            <CardDescription className="text-primary-foreground/80">
              Available balance
            </CardDescription>
            <CardTitle
              className="tabular text-4xl font-semibold tracking-tight"
              data-testid="wallet-balance"
            >
              {formatMoney(wallet.available)}
            </CardTitle>
            <CardAction>
              <Button
                variant="ghost"
                size="icon"
                className="text-primary-foreground hover:bg-primary-foreground/15 hover:text-primary-foreground"
                aria-label="Refresh balance"
                disabled={refreshing}
                onClick={() => {
                  setRefreshing(true);
                  reload();
                }}
              >
                <RefreshCw
                  className={refreshing ? "animate-spin" : undefined}
                />
              </Button>
            </CardAction>
          </CardHeader>
          <CardContent className="flex flex-wrap gap-2">
            <AddFundsDialog buyerId={buyerId} wallet={wallet} onDone={updated}>
              <Button variant="secondary">
                <Plus /> Add test funds
              </Button>
            </AddFundsDialog>
            <TopUpDialog buyerId={buyerId} wallet={wallet} onDone={updated}>
              <Button variant="secondary">
                <CreditCard /> Top up by card
              </Button>
            </TopUpDialog>
            <SendMoneyDialog buyerId={buyerId} wallet={wallet} onDone={updated}>
              <Button variant="secondary">
                <Send /> Send money
              </Button>
            </SendMoneyDialog>
          </CardContent>
        </Card>

        <Card>
          <CardHeader>
            <CardTitle>Recent activity</CardTitle>
            <CardDescription>
              What you did from this browser. Your full statement arrives with
              the ledger history API.
            </CardDescription>
          </CardHeader>
          <CardContent>
            {activity.length === 0 ? (
              <p className="text-muted-foreground py-6 text-center text-sm">
                Nothing yet. Add test funds to get started.
              </p>
            ) : (
              <ul className="divide-y">
                {activity.map((entry) => (
                  <ActivityRow key={entry.id} entry={entry} />
                ))}
              </ul>
            )}
          </CardContent>
        </Card>
      </div>

      <div className="space-y-6">
        <VerifyCallout />
        <Card>
          <CardHeader>
            <CardTitle className="text-base">Cards</CardTitle>
            <CardDescription>Your default card is ready at checkout.</CardDescription>
          </CardHeader>
          <CardContent>
            <SavedCardsPanel hasAccount={Boolean(email)} />
          </CardContent>
        </Card>
        <Card>
          <CardHeader>
            <CardTitle className="text-base">
              {email ? "Your account" : "Your buyer id"}
            </CardTitle>
            <CardDescription>
              {email ? (
                <>
                  Signed in as{" "}
                  <span
                    className="text-foreground font-medium"
                    data-testid="viewer-email"
                  >
                    {email}
                  </span>
                  . Share your buyer id so someone can send you money.
                </>
              ) : (
                "Sandbox guest. Share your buyer id so someone can send you money."
              )}
            </CardDescription>
          </CardHeader>
          <CardContent className="space-y-3">
            <CopyField value={buyerId} />
            <Button
              variant="outline"
              className="w-full"
              onClick={() => {
                clearBuyerToken();
                setState({ kind: "signedOut" });
              }}
            >
              <LogOut /> Sign out
            </Button>
          </CardContent>
        </Card>
      </div>
    </div>
  );
}

const ACTIVITY = {
  funded: {
    icon: ArrowDownLeft,
    label: "Test funds added",
    sign: "+",
    tone: "text-success",
  },
  sent: { icon: ArrowUpRight, label: "Sent", sign: "−", tone: "" },
  paid: { icon: ShoppingBag, label: "Paid an order", sign: "−", tone: "" },
  topup: {
    icon: CreditCard,
    label: "Topped up by card",
    sign: "+",
    tone: "text-success",
  },
} as const;

function ActivityRow({ entry }: { entry: Activity }) {
  const meta = ACTIVITY[entry.kind];
  const Icon = meta.icon;
  return (
    <li className="flex items-center gap-3 py-3">
      <span className="bg-muted grid size-9 place-items-center rounded-full">
        <Icon className="size-4" aria-hidden />
      </span>
      <span className="flex min-w-0 flex-1 flex-col">
        <span className="text-sm font-medium">{meta.label}</span>
        <span className="text-muted-foreground truncate text-xs">
          {entry.counterparty ? `To ${entry.counterparty} · ` : ""}
          {new Date(entry.at).toLocaleString()}
        </span>
      </span>
      <span className={`tabular text-sm font-medium ${meta.tone}`}>
        {meta.sign}
        {formatMoney(entry.amount)}
      </span>
    </li>
  );
}

function CopyField({ value }: { value: string }) {
  const [copied, setCopied] = useState(false);
  return (
    <div className="bg-muted/50 flex items-center gap-2 rounded-md border py-1 pr-1 pl-3">
      <code
        className="flex-1 truncate font-mono text-xs"
        data-testid="buyer-id"
      >
        {value}
      </code>
      <Button
        variant="ghost"
        size="icon"
        className="size-7"
        aria-label="Copy buyer id"
        onClick={async () => {
          try {
            await navigator.clipboard.writeText(value);
            setCopied(true);
            setTimeout(() => setCopied(false), 1500);
          } catch {
            toast.error("Could not copy. Select the id and copy it instead.");
          }
        }}
      >
        {copied ? <Check /> : <Copy />}
      </Button>
    </div>
  );
}

function WalletSkeleton() {
  return (
    <div
      className="grid gap-6 lg:grid-cols-[1fr_20rem]"
      aria-busy="true"
      aria-label="Loading wallet"
    >
      <div className="space-y-6">
        <Skeleton className="h-44 w-full rounded-xl" />
        <Skeleton className="h-56 w-full rounded-xl" />
      </div>
      <Skeleton className="h-48 w-full rounded-xl" />
    </div>
  );
}
