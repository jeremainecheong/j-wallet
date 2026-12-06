"use client";

import {
  ArrowDownLeft,
  ArrowUpRight,
  Check,
  ChevronRight,
  Copy,
  CreditCard,
  LogOut,
  Plus,
  QrCode,
  RefreshCw,
  Send,
  ShieldAlert,
  ShieldCheck,
  ShoppingBag,
} from "lucide-react";
import Link from "next/link";
import { useCallback, useEffect, useState } from "react";
import { toast } from "sonner";
import { CardBrand, brandName } from "@/components/buyer/CardBrand";
import { SavedCardsPanel } from "@/components/buyer/SavedCardsPanel";
import { SignInCard } from "@/components/buyer/SignInCard";
import { WalletNav, useWalletView, type WalletView } from "@/components/buyer/WalletNav";
import { IdentityBadge } from "@/components/identity/IdentityBadge";
import { useBuyerIdentity } from "@/components/identity/useBuyerIdentity";
import { ThemeToggle } from "@/components/shell/ThemeToggle";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogHeader,
  DialogTitle,
  DialogTrigger,
} from "@/components/ui/dialog";
import { Skeleton } from "@/components/ui/skeleton";
import { SAVED_CARDS_QUERY, type SavedCard, type SavedCardsData } from "@/graphql/cards";
import { WALLET_QUERY, type Wallet, type WalletData } from "@/graphql/wallet";
import { clearBuyerToken } from "@/lib/buyerSession";
import { GraphQLRequestError, graphql } from "@/lib/graphql";
import { formatMoney } from "@/lib/money";
import { cn } from "@/lib/utils";
import { readActivity, type Activity } from "@/lib/walletActivity";
import { AddFundsDialog, SendMoneyDialog } from "./WalletDialogs";
import { TopUpDialog } from "./TopUpDialog";

type State =
  | { kind: "loading" }
  | { kind: "signedOut" }
  | { kind: "failed"; message: string }
  | { kind: "ready"; buyerId: string; email: string | null; wallet: Wallet };

type Ready = Extract<State, { kind: "ready" }>;

export function WalletHome() {
  const [state, setState] = useState<State>({ kind: "loading" });
  const [activity, setActivity] = useState<Activity[]>([]);
  const [refreshing, setRefreshing] = useState(false);
  const [view, go] = useWalletView();

  const [version, setVersion] = useState(0);
  const reload = useCallback(() => setVersion((v) => v + 1), []);

  useEffect(() => {
    const controller = new AbortController();
    graphql<WalletData, { currency: string }>(WALLET_QUERY, { currency: "USD" }, { signal: controller.signal })
      .then(({ viewer }) => {
        if (!viewer) return setState({ kind: "signedOut" });
        setState({ kind: "ready", buyerId: viewer.id, email: viewer.email, wallet: viewer.wallet });
        setActivity(readActivity(viewer.id));
      })
      .catch((error: unknown) => {
        if (controller.signal.aborted) return;
        if (error instanceof GraphQLRequestError && error.code === "UNAUTHENTICATED") {
          clearBuyerToken();
          return setState({ kind: "signedOut" });
        }
        setState({ kind: "failed", message: error instanceof Error ? error.message : "Something went wrong." });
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

  const updated = (next: Wallet, entries: Activity[]) => {
    setState({ ...state, wallet: next });
    setActivity(entries);
  };
  const signOut = () => {
    clearBuyerToken();
    go("home");
    setState({ kind: "signedOut" });
  };

  return (
    <div className="mx-auto max-w-lg pb-24 md:pb-0">
      <WalletNav view={view} onChange={go} />
      {view === "home" && (
        <HomeView
          state={state}
          activity={activity}
          refreshing={refreshing}
          onRefresh={() => {
            setRefreshing(true);
            reload();
          }}
          onDone={updated}
          go={go}
        />
      )}
      {view === "activity" && <ActivityView activity={activity} />}
      {view === "cards" && <CardsView hasAccount={Boolean(state.email)} />}
      {view === "account" && <AccountView state={state} onSignOut={signOut} />}
    </div>
  );
}

function HomeView({
  state,
  activity,
  refreshing,
  onRefresh,
  onDone,
  go,
}: {
  state: Ready;
  activity: Activity[];
  refreshing: boolean;
  onRefresh: () => void;
  onDone: (wallet: Wallet, entries: Activity[]) => void;
  go: (view: WalletView) => void;
}) {
  const { buyerId, email, wallet } = state;
  return (
    <div className="space-y-8">
      <section className="space-y-5" aria-label="Balance">
        <div className="bg-wallet text-wallet-foreground rounded-3xl px-6 pt-5 pb-6">
          <div className="flex items-center justify-between">
            <p className="text-wallet-foreground/70 text-sm">Balance</p>
            <Button
              variant="ghost"
              size="icon"
              className="text-wallet-foreground/80 hover:bg-wallet-foreground/10 hover:text-wallet-foreground -mr-2 size-9"
              aria-label="Refresh balance"
              disabled={refreshing}
              onClick={onRefresh}
            >
              <RefreshCw className={refreshing ? "animate-spin" : undefined} />
            </Button>
          </div>
          <p className="tabular mt-1 text-[2.75rem] leading-none font-semibold tracking-tight" data-testid="wallet-balance">
            {formatMoney(wallet.available)}
          </p>
          <p className="text-wallet-foreground/70 mt-3 truncate text-sm">
            {email ?? "Sandbox guest"} · test money
          </p>
        </div>
        <div className="grid grid-cols-4 gap-2">
          <AddFundsDialog buyerId={buyerId} wallet={wallet} onDone={onDone}>
            <QuickAction icon={Plus} label="Test funds" />
          </AddFundsDialog>
          <TopUpDialog buyerId={buyerId} wallet={wallet} onDone={onDone}>
            <QuickAction icon={CreditCard} label="Card top-up" />
          </TopUpDialog>
          <SendMoneyDialog buyerId={buyerId} wallet={wallet} onDone={onDone}>
            <QuickAction icon={Send} label="Send" />
          </SendMoneyDialog>
          <ReceiveDialog buyerId={buyerId}>
            <QuickAction icon={QrCode} label="Receive" />
          </ReceiveDialog>
        </div>
      </section>

      <Section title="Pay with" action={<TextButton onClick={() => go("cards")}>Manage</TextButton>}>
        <DefaultCardRow hasAccount={Boolean(email)} onOpen={() => go("cards")} />
      </Section>

      <Section
        title="Recent activity"
        action={activity.length > 0 ? <TextButton onClick={() => go("activity")}>See all</TextButton> : null}
      >
        {activity.length === 0 ? (
          <EmptyActivity />
        ) : (
          <ul className="surface divide-y px-4">
            {activity.slice(0, 4).map((entry) => (
              <ActivityRow key={entry.id} entry={entry} />
            ))}
          </ul>
        )}
      </Section>

      <LevelRow />
    </div>
  );
}

function ActivityView({ activity }: { activity: Activity[] }) {
  const groups = groupByDay(activity);
  return (
    <div className="space-y-6">
      <ViewHeader title="Activity" note="Showing activity from this device." />
      {activity.length === 0 ? (
        <EmptyActivity />
      ) : (
        groups.map(([day, entries]) => (
          <Section key={day} title={day}>
            <ul className="surface divide-y px-4">
              {entries.map((entry) => (
                <ActivityRow key={entry.id} entry={entry} />
              ))}
            </ul>
          </Section>
        ))
      )}
    </div>
  );
}

function CardsView({ hasAccount }: { hasAccount: boolean }) {
  return (
    <div className="space-y-6">
      <ViewHeader title="Cards" note="Your default card is picked first at checkout, so paying is one tap." />
      <div className="surface p-4">
        <SavedCardsPanel hasAccount={hasAccount} />
      </div>
    </div>
  );
}

function AccountView({ state, onSignOut }: { state: Ready; onSignOut: () => void }) {
  const { buyerId, email } = state;
  return (
    <div className="space-y-6">
      <ViewHeader title="Account" />
      <div className="surface flex items-center gap-4 p-4">
        <span className="bg-primary/10 text-primary grid size-12 shrink-0 place-items-center rounded-full text-lg font-semibold uppercase">
          {(email ?? "G").charAt(0)}
        </span>
        <span className="min-w-0 flex-1">
          <span className="block truncate font-medium" data-testid="viewer-email">
            {email ?? "Sandbox guest"}
          </span>
          <span className="text-muted-foreground block text-sm">
            {email ? "Signs in with a one-time code" : "Sign in with your email to keep this wallet"}
          </span>
        </span>
      </div>
      <Section title="Account level">
        <LevelRow always />
      </Section>
      <Section title="Your buyer id">
        <div className="surface space-y-3 p-4">
          <p className="text-muted-foreground text-sm">Share it so someone can send you money.</p>
          <CopyField value={buyerId} />
        </div>
      </Section>
      <div className="surface divide-y">
        <div className="flex items-center justify-between px-4 py-2">
          <span className="text-sm font-medium">Appearance</span>
          <ThemeToggle />
        </div>
        <button
          type="button"
          onClick={onSignOut}
          className="text-destructive hover:bg-muted/50 flex w-full items-center gap-2 rounded-b-2xl px-4 py-3.5 text-sm font-medium"
        >
          <LogOut className="size-4" aria-hidden /> Sign out
        </button>
      </div>
    </div>
  );
}

function ViewHeader({ title, note }: { title: string; note?: string }) {
  return (
    <header className="space-y-1 px-4">
      <h1 className="text-2xl font-semibold tracking-tight">{title}</h1>
      {note && <p className="text-muted-foreground text-sm">{note}</p>}
    </header>
  );
}

function Section({ title, action, children }: { title: string; action?: React.ReactNode; children: React.ReactNode }) {
  return (
    <section className="space-y-2.5">
      <div className="flex min-h-8 items-center justify-between pl-4">
        <h2 className="text-muted-foreground text-sm font-medium">{title}</h2>
        {action}
      </div>
      {children}
    </section>
  );
}

function TextButton({ onClick, children }: { onClick: () => void; children: React.ReactNode }) {
  return (
    <Button variant="ghost" size="sm" className="text-primary hover:text-primary h-8" onClick={onClick}>
      {children}
    </Button>
  );
}

// Round action with its label underneath; the dialog trigger passes its props through.
function QuickAction({
  icon: Icon,
  label,
  ...props
}: { icon: typeof Plus; label: string } & React.ComponentProps<"button">) {
  return (
    <button
      type="button"
      className="pressable focus-visible:ring-ring/50 group flex flex-col items-center gap-2 rounded-xl py-1 text-sm font-medium outline-none focus-visible:ring-[3px]"
      {...props}
    >
      <span className="surface ring-foreground/8 group-hover:bg-accent grid size-14 place-items-center rounded-full ring-1 dark:bg-white/8">
        <Icon className="size-5" strokeWidth={1.75} aria-hidden />
      </span>
      {label}
    </button>
  );
}

const LEVEL_PROMPT = {
  SUBMIT_PROFILE: "Add your name to send money and raise limits",
  VERIFY_IDENTITY: "Verify your identity to raise your limits",
  WAIT: "We are checking your document",
  NONE: "Verified. See your limits",
} as const;

// One-line account level. Home shows it only while there is a step to take;
// Account always shows it.
function LevelRow({ always = false }: { always?: boolean }) {
  const { state } = useBuyerIdentity();
  if (state.kind !== "ready" || (!always && state.identity.nextAction === "NONE")) return null;
  const { tier, nextAction } = state.identity;
  const done = nextAction === "NONE";
  const Icon = done ? ShieldCheck : ShieldAlert;
  return (
    <Link
      href="/wallet/verify"
      className="surface pressable hover:bg-accent/40 flex min-h-14 items-center gap-3 px-4 py-3"
      data-testid="verify-row"
    >
      <Icon className={cn("size-5 shrink-0", done ? "text-success" : "text-warning")} aria-hidden />
      <span className="min-w-0 flex-1 text-sm">
        <span className="sr-only">{tier}: </span>
        {LEVEL_PROMPT[nextAction]}
      </span>
      {always && <IdentityBadge tier={tier} />}
      <ChevronRight className="text-muted-foreground size-5 shrink-0" aria-hidden />
    </Link>
  );
}

function DefaultCardRow({ hasAccount, onOpen }: { hasAccount: boolean; onOpen: () => void }) {
  const [card, setCard] = useState<SavedCard | null | undefined>(hasAccount ? undefined : null);
  useEffect(() => {
    if (!hasAccount) return;
    const controller = new AbortController();
    graphql<SavedCardsData>(SAVED_CARDS_QUERY, {}, { signal: controller.signal })
      .then(({ viewer }) => {
        const cards = viewer?.paymentMethods ?? [];
        setCard(cards.find((c) => c.isDefault) ?? cards[0] ?? null);
      })
      .catch(() => {
        if (!controller.signal.aborted) setCard(null);
      });
    return () => controller.abort();
  }, [hasAccount]);

  if (card === undefined) return <Skeleton className="h-[4.5rem] rounded-2xl" />;
  return (
    <button
      type="button"
      onClick={onOpen}
      className="surface pressable hover:bg-accent/40 flex w-full items-center gap-3 p-4 text-left"
      data-testid="default-card"
    >
      {card ? (
        <CardBrand brand={card.brand} />
      ) : (
        <span className="bg-muted grid h-7 w-11 place-items-center rounded-[5px]">
          <Plus className="size-4" aria-hidden />
        </span>
      )}
      <span className="min-w-0 flex-1">
        <span className="block text-sm font-medium">
          {card ? `${brandName(card.brand)} •••• ${card.last4}` : hasAccount ? "Add a card" : "Cards need an account"}
        </span>
        <span className="text-muted-foreground block text-sm">
          {card
            ? "Picked first at checkout"
            : hasAccount
              ? "Save one to pay in one tap"
              : "Sign in with your email to save cards"}
        </span>
      </span>
      <ChevronRight className="text-muted-foreground size-5 shrink-0" aria-hidden />
    </button>
  );
}

function EmptyActivity() {
  return (
    <div className="surface px-6 py-8 text-center">
      <p className="font-medium">No activity yet</p>
      <p className="text-muted-foreground mt-1 text-sm">Add test funds or pay an order, and it shows up here.</p>
    </div>
  );
}

const ACTIVITY = {
  funded: { icon: ArrowDownLeft, label: "Test funds added", sign: "+", tone: "text-success" },
  sent: { icon: ArrowUpRight, label: "Sent", sign: "−", tone: "" },
  paid: { icon: ShoppingBag, label: "Paid an order", sign: "−", tone: "" },
  topup: { icon: CreditCard, label: "Topped up by card", sign: "+", tone: "text-success" },
} as const;

function ActivityRow({ entry }: { entry: Activity }) {
  const meta = ACTIVITY[entry.kind];
  const Icon = meta.icon;
  const at = new Date(entry.at);
  return (
    <li className="flex items-center gap-3 py-3.5">
      <span className="bg-muted grid size-10 shrink-0 place-items-center rounded-full">
        <Icon className="size-4" aria-hidden />
      </span>
      <span className="flex min-w-0 flex-1 flex-col">
        <span className="truncate text-sm font-medium">
          {meta.label}
          {entry.counterparty ? ` ${entry.kind === "paid" ? "·" : "to"} ${entry.counterparty}` : ""}
        </span>
        <span className="text-muted-foreground text-sm">{shortWhen(at)}</span>
      </span>
      <span className={cn("tabular text-sm font-medium", meta.tone)}>
        {meta.sign}
        {formatMoney(entry.amount)}
      </span>
    </li>
  );
}

function ReceiveDialog({ buyerId, children }: { buyerId: string; children: React.ReactNode }) {
  return (
    <Dialog>
      <DialogTrigger asChild>{children}</DialogTrigger>
      <DialogContent className="sm:max-w-md">
        <DialogHeader>
          <DialogTitle>Receive money</DialogTitle>
          <DialogDescription>
            Share your buyer id. Anyone with a J-Wallet can send you money with it.
          </DialogDescription>
        </DialogHeader>
        <CopyField value={buyerId} />
      </DialogContent>
    </Dialog>
  );
}

function CopyField({ value }: { value: string }) {
  const [copied, setCopied] = useState(false);
  return (
    <div className="bg-muted flex items-center gap-2 rounded-xl py-1 pr-1 pl-3">
      <code className="flex-1 truncate font-mono text-sm" data-testid="buyer-id">
        {value}
      </code>
      <Button
        variant="ghost"
        size="icon"
        className="size-9"
        aria-label="Copy buyer id"
        onClick={async () => {
          try {
            await navigator.clipboard.writeText(value);
            setCopied(true);
            toast.success("Buyer id copied");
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
    <div className="mx-auto max-w-lg space-y-5" aria-busy="true" aria-label="Loading wallet">
      <Skeleton className="hidden h-11 rounded-full md:block" />
      <Skeleton className="h-40 w-full rounded-3xl" />
      <div className="grid grid-cols-4 gap-2">
        {[0, 1, 2, 3].map((i) => (
          <Skeleton key={i} className="mx-auto size-14 rounded-full" />
        ))}
      </div>
      <Skeleton className="h-[4.5rem] w-full rounded-2xl" />
      <Skeleton className="h-48 w-full rounded-2xl" />
    </div>
  );
}

function sameDay(a: Date, b: Date) {
  return a.toDateString() === b.toDateString();
}

function dayLabel(at: Date, now = new Date()): string {
  const yesterday = new Date(now);
  yesterday.setDate(now.getDate() - 1);
  if (sameDay(at, now)) return "Today";
  if (sameDay(at, yesterday)) return "Yesterday";
  return at.toLocaleDateString(undefined, {
    month: "short",
    day: "numeric",
    ...(at.getFullYear() === now.getFullYear() ? {} : { year: "numeric" }),
  });
}

function shortWhen(at: Date): string {
  const time = at.toLocaleTimeString(undefined, { hour: "numeric", minute: "2-digit" });
  const day = dayLabel(at);
  return day === "Today" ? time : `${day}, ${time}`;
}

function groupByDay(activity: Activity[]): [string, Activity[]][] {
  const groups = new Map<string, Activity[]>();
  for (const entry of activity) {
    const day = dayLabel(new Date(entry.at));
    groups.set(day, [...(groups.get(day) ?? []), entry]);
  }
  return [...groups];
}

