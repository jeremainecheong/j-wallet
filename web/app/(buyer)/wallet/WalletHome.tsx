"use client";

import {
  Check,
  ChevronRight,
  Copy,
  CreditCard,
  Loader2,
  LogOut,
  Plus,
  QrCode,
  RefreshCw,
  Send,
  ShieldAlert,
  ShieldCheck,
} from "@/components/icons";
import Image from "next/image";
import Link from "next/link";
import { useCallback, useEffect, useRef, useState } from "react";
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
  DialogFooter,
  DialogHeader,
  DialogTitle,
  DialogTrigger,
} from "@/components/ui/dialog";
import { Skeleton } from "@/components/ui/skeleton";
import { SIGN_OUT_EVERYWHERE_MUTATION, type SignOutEverywhereData } from "@/graphql/auth";
import { SAVED_CARDS_QUERY, type SavedCard, type SavedCardsData } from "@/graphql/cards";
import {
  ACTIVITY_QUERY,
  WALLET_QUERY,
  type ActivityData,
  type ActivityEntry,
  type ActivityVariables,
  type Wallet,
  type WalletData,
} from "@/graphql/wallet";
import { ActivityRow, EmptyActivity, groupByDay } from "@/components/buyer/ActivityList";
import { LogoMark } from "@/components/shell/Logo";
import { clearBuyerToken } from "@/lib/buyerSession";
import { GraphQLRequestError, graphql } from "@/lib/graphql";
import { formatMoney } from "@/lib/money";
import { cn } from "@/lib/utils";
import { AddFundsDialog, SendMoneyDialog } from "./WalletDialogs";
import { TopUpDialog } from "./TopUpDialog";

type State =
  | { kind: "loading" }
  | { kind: "signedOut" }
  | { kind: "failed"; message: string }
  | { kind: "ready"; buyerId: string; email: string | null; wallet: Wallet; recent: ActivityEntry[] };

type Ready = Extract<State, { kind: "ready" }>;

export function WalletHome() {
  const [state, setState] = useState<State>({ kind: "loading" });
  const [refreshing, setRefreshing] = useState(false);
  const [view, go] = useWalletView();

  const [version, setVersion] = useState(0);
  const reload = useCallback(() => setVersion((v) => v + 1), []);

  useEffect(() => {
    const controller = new AbortController();
    graphql<WalletData, { currency: string }>(WALLET_QUERY, { currency: "USD" }, { signal: controller.signal })
      .then(({ viewer }) => {
        if (!viewer) return setState({ kind: "signedOut" });
        const { activity, ...wallet } = viewer.wallet;
        setState({ kind: "ready", buyerId: viewer.id, email: viewer.email, wallet, recent: activity.entries });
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
      <div className="mx-auto max-w-md space-y-4">
        <div className="bg-vault ring-foil rise-in relative isolate overflow-hidden rounded-[2rem] p-7">
          <Image
            src="/art/wallet.webp"
            alt=""
            width={800}
            height={800}
            priority
            className="absolute -top-8 -right-20 -z-10 w-56 max-w-none opacity-90 [mask-image:radial-gradient(closest-side,black_70%,transparent)]"
          />
          <LogoMark className="size-11 shadow-lg" />
          <h1 className="font-display mt-16 max-w-[15rem] text-[2.6rem] leading-[1.02]">
            Your wallet, <em className="text-foil">one tap</em> from paid.
          </h1>
          <p className="text-vault-muted mt-3 text-sm">A balance, saved cards and one-tap checkout. Sandbox money only.</p>
        </div>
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

  // A move returns the new balance at once; the statement catches up on reload.
  const updated = (next: Wallet) => {
    setState({ ...state, wallet: next });
    reload();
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
          refreshing={refreshing}
          onRefresh={() => {
            setRefreshing(true);
            reload();
          }}
          onDone={updated}
          go={go}
        />
      )}
      {view === "activity" && <ActivityView currency={state.wallet.currency} version={version} />}
      {view === "cards" && <CardsView hasAccount={Boolean(state.email)} />}
      {view === "account" && <AccountView state={state} onSignOut={signOut} />}
    </div>
  );
}

function HomeView({
  state,
  refreshing,
  onRefresh,
  onDone,
  go,
}: {
  state: Ready;
  refreshing: boolean;
  onRefresh: () => void;
  onDone: (wallet: Wallet) => void;
  go: (view: WalletView) => void;
}) {
  const { buyerId, email, wallet, recent } = state;
  return (
    <div className="space-y-7">
      <section className="rise-in space-y-5" aria-label="Balance">
        <BalanceCard wallet={wallet} email={email} refreshing={refreshing} onRefresh={onRefresh} />
        <div className="grid grid-cols-4 gap-2">
          <AddFundsDialog buyerId={buyerId} wallet={wallet} onDone={onDone}>
            <QuickAction icon={Plus} label="Test funds" primary />
          </AddFundsDialog>
          <TopUpDialog buyerId={buyerId} wallet={wallet} onDone={onDone}>
            <QuickAction icon={CreditCard} label="Card top-up" />
          </TopUpDialog>
          <SendMoneyDialog buyerId={buyerId} email={email} wallet={wallet} onDone={onDone}>
            <QuickAction icon={Send} label="Send" />
          </SendMoneyDialog>
          <ReceiveDialog buyerId={buyerId} email={email}>
            <QuickAction icon={QrCode} label="Receive" />
          </ReceiveDialog>
        </div>
      </section>

      <div className="rise-in" style={{ "--i": 1 } as React.CSSProperties}>
        <Section title="Pay with" action={<TextButton onClick={() => go("cards")}>Manage</TextButton>}>
          <DefaultCardRow hasAccount={Boolean(email)} onOpen={() => go("cards")} />
        </Section>
      </div>

      <div className="rise-in" style={{ "--i": 2 } as React.CSSProperties}>
        <Section
          title="Recent activity"
          action={recent.length > 0 ? <TextButton onClick={() => go("activity")}>See all</TextButton> : null}
        >
          {recent.length === 0 ? (
            <EmptyActivity />
          ) : (
            <ul className="surface divide-y px-4" data-testid="recent-activity">
              {recent.slice(0, 4).map((entry) => (
                <ActivityRow key={entry.id} entry={entry} withDay />
              ))}
            </ul>
          )}
        </Section>
      </div>

      <div className="rise-in" style={{ "--i": 3 } as React.CSSProperties}>
        <LevelRow />
      </div>
    </div>
  );
}

// The hero: balance on the brand gradient, counted up when it changes.
function BalanceCard({
  wallet,
  email,
  refreshing,
  onRefresh,
}: {
  wallet: Wallet;
  email: string | null;
  refreshing: boolean;
  onRefresh: () => void;
}) {
  const shown = useCountUp(Number(wallet.available.amountMinor));
  return (
    <div className="bg-brand ring-foil sheen relative isolate overflow-hidden rounded-[2rem] px-6 pt-5 pb-6 text-white">
      <div className="flex items-center justify-between">
        <p className="flex items-center gap-2 text-sm font-medium text-white/80">
          <LogoMark className="size-6 shadow-md" /> Available balance
        </p>
        <Button
          variant="ghost"
          size="icon"
          className="-mr-2 size-9 text-white/80 hover:bg-white/15 hover:text-white"
          aria-label="Refresh balance"
          disabled={refreshing}
          onClick={onRefresh}
        >
          <RefreshCw className={refreshing ? "animate-spin" : undefined} />
        </Button>
      </div>
      <p className="tabular mt-6 text-[3.1rem] leading-none font-semibold tracking-[-0.035em] drop-shadow-[0_2px_12px_oklch(0.2_0.06_160/0.5)]" data-testid="wallet-balance">
        {formatMoney({ amountMinor: String(shown), currency: wallet.currency })}
      </p>
      <div className="mt-7 flex items-center gap-2 text-sm text-white/80">
        <span className="bg-gold/90 text-gold-foreground rounded-full px-2.5 py-0.5 font-semibold whitespace-nowrap">{wallet.currency}</span>
        <span className="rounded-full bg-white/12 px-2.5 py-0.5 whitespace-nowrap backdrop-blur">Test money</span>
        <span className="ml-auto truncate font-mono text-xs tracking-wide text-white/70">{email ?? "Guest"}</span>
      </div>
    </div>
  );
}

// Animates a number to its new value; jumps straight there when motion is reduced.
function useCountUp(target: number, ms = 650) {
  const [value, setValue] = useState(target);
  const from = useRef(target);
  useEffect(() => {
    const start = from.current;
    from.current = target;
    if (start === target) return;
    const reduce = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    const began = performance.now();
    let frame = requestAnimationFrame(function step(now) {
      const t = reduce ? 1 : Math.min(1, (now - began) / ms);
      const eased = 1 - Math.pow(1 - t, 3);
      setValue(Math.round(start + (target - start) * eased));
      if (t < 1) frame = requestAnimationFrame(step);
    });
    return () => cancelAnimationFrame(frame);
  }, [target, ms]);
  return value;
}

function ActivityView({ currency, version }: { currency: string; version: number }) {
  const [entries, setEntries] = useState<ActivityEntry[] | null>(null);
  const [cursor, setCursor] = useState<string | null>(null);
  const [loadingMore, setLoadingMore] = useState(false);
  const [failed, setFailed] = useState(false);

  const load = useCallback(
    async (after: string | null, signal?: AbortSignal) => {
      const { viewer } = await graphql<ActivityData, ActivityVariables>(
        ACTIVITY_QUERY,
        { currency, first: 25, after },
        { signal },
      );
      return viewer?.wallet.activity ?? { entries: [], nextCursor: null };
    },
    [currency],
  );

  useEffect(() => {
    const controller = new AbortController();
    load(null, controller.signal)
      .then((page) => {
        setEntries(page.entries);
        setCursor(page.nextCursor);
        setFailed(false);
      })
      .catch(() => {
        if (!controller.signal.aborted) setFailed(true);
      });
    return () => controller.abort();
  }, [load, version]);

  async function more() {
    if (!cursor) return;
    setLoadingMore(true);
    try {
      const page = await load(cursor);
      setEntries((list) => [...(list ?? []), ...page.entries]);
      setCursor(page.nextCursor);
    } catch {
      toast.error("Could not load older activity. Try again.");
    } finally {
      setLoadingMore(false);
    }
  }

  return (
    <div className="space-y-6">
      <ViewHeader title="Activity" note="Your purchases and balance movements, straight from the ledger." />
      {failed ? (
        <Alert variant="destructive">
          <AlertTitle>Could not load your activity</AlertTitle>
          <AlertDescription>Refresh the page to try again.</AlertDescription>
        </Alert>
      ) : entries === null ? (
        <Skeleton className="h-64 rounded-2xl" />
      ) : entries.length === 0 ? (
        <EmptyActivity />
      ) : (
        <>
          {groupByDay(entries).map(([day, group], index) => (
            <div key={day} className="rise-in" style={{ "--i": Math.min(index, 4) } as React.CSSProperties}>
              <Section title={day}>
                <ul className="surface divide-y px-4">
                  {group.map((entry) => (
                    <ActivityRow key={entry.id} entry={entry} />
                  ))}
                </ul>
              </Section>
            </div>
          ))}
          {cursor && (
            <Button variant="outline" className="w-full" onClick={() => void more()} disabled={loadingMore}>
              {loadingMore && <Loader2 className="animate-spin" />}
              Show older activity
            </Button>
          )}
        </>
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
        <span className="bg-vault text-gold font-display grid size-14 shrink-0 place-items-center rounded-full text-2xl uppercase">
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
      {email && <SignOutEverywhere onDone={onSignOut} />}
    </div>
  );
}

// Ends the buyer's sessions on every device, this one included.
function SignOutEverywhere({ onDone }: { onDone: () => void }) {
  const [open, setOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  async function confirm() {
    setBusy(true);
    try {
      const { signOutEverywhere: result } = await graphql<SignOutEverywhereData>(SIGN_OUT_EVERYWHERE_MUTATION);
      if (!result.signedOut) {
        toast.error(result.errors[0]?.message ?? "Could not sign out everywhere. Try again.");
        return;
      }
      setOpen(false);
      toast.success("Signed out on every device");
      onDone();
    } catch {
      toast.error("Could not reach jwallet. Check your connection and try again.");
    } finally {
      setBusy(false);
    }
  }
  return (
    <Dialog open={open} onOpenChange={(next) => !busy && setOpen(next)}>
      <div className="px-4 text-center">
        <DialogTrigger asChild>
          <button type="button" className="text-muted-foreground hover:text-foreground text-sm underline-offset-4 hover:underline">
            Sign out of all devices
          </button>
        </DialogTrigger>
      </div>
      <DialogContent className="sm:max-w-sm">
        <DialogHeader>
          <DialogTitle>Sign out everywhere?</DialogTitle>
          <DialogDescription>
            Every phone and browser signed in to this wallet is signed out, this one too. Your balance and saved cards stay.
          </DialogDescription>
        </DialogHeader>
        <DialogFooter>
          <Button variant="outline" onClick={() => setOpen(false)} disabled={busy}>
            Cancel
          </Button>
          <Button variant="destructive" onClick={confirm} disabled={busy}>
            {busy && <Loader2 className="animate-spin" />}
            Sign out everywhere
          </Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}

function ViewHeader({ title, note }: { title: string; note?: string }) {
  return (
    <header className="space-y-1 px-4">
      <h1 className="font-display text-[2.6rem] leading-none">{title}</h1>
      {note && <p className="text-muted-foreground text-sm">{note}</p>}
    </header>
  );
}

function Section({ title, action, children }: { title: string; action?: React.ReactNode; children: React.ReactNode }) {
  return (
    <section className="space-y-2.5">
      <div className="flex min-h-8 items-center justify-between pl-4">
        <h2 className="text-muted-foreground text-xs font-semibold tracking-[0.12em] uppercase">{title}</h2>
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
// The first action is the gold one; the rest are vault discs with gold icons.
function QuickAction({
  icon: Icon,
  label,
  primary = false,
  ...props
}: { icon: typeof Plus; label: string; primary?: boolean } & React.ComponentProps<"button">) {
  return (
    <button
      type="button"
      className="pressable focus-visible:ring-ring/50 group flex flex-col items-center gap-2 rounded-xl py-1 text-[0.8rem] font-medium outline-none focus-visible:ring-[3px]"
      {...props}
    >
      <span
        className={cn(
          "grid size-15 place-items-center rounded-full transition-transform duration-200 group-hover:-translate-y-0.5",
          primary
            ? "bg-gold text-gold-foreground shadow-[inset_0_1px_0_oklch(1_0_0/0.5),0_10px_24px_-10px_oklch(0.75_0.15_80/0.8)]"
            : "bg-vault text-gold shadow-[0_10px_24px_-12px_oklch(0.2_0.05_160/0.7)] ring-1 ring-white/10",
        )}
      >
        <Icon className="size-6" aria-hidden />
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

function ReceiveDialog({ buyerId, email, children }: { buyerId: string; email: string | null; children: React.ReactNode }) {
  return (
    <Dialog>
      <DialogTrigger asChild>{children}</DialogTrigger>
      <DialogContent className="sm:max-w-md">
        <DialogHeader>
          <DialogTitle>Receive money</DialogTitle>
          <DialogDescription>
            {email
              ? "Share your email. Anyone with a jwallet can send you money with it."
              : "Share your buyer id. Sign in with your email and people can send to that instead."}
          </DialogDescription>
        </DialogHeader>
        {email && <CopyField value={email} what="Email" testId="receive-email" />}
        <CopyField value={buyerId} what="Buyer id" />
      </DialogContent>
    </Dialog>
  );
}

function CopyField({ value, what = "Buyer id", testId = "buyer-id" }: { value: string; what?: string; testId?: string }) {
  const [copied, setCopied] = useState(false);
  return (
    <div className="bg-muted flex items-center gap-2 rounded-xl py-1 pr-1 pl-3">
      <code className="flex-1 truncate font-mono text-sm" data-testid={testId}>
        {value}
      </code>
      <Button
        variant="ghost"
        size="icon"
        className="size-9"
        aria-label={`Copy ${what.toLowerCase()}`}
        onClick={async () => {
          try {
            await navigator.clipboard.writeText(value);
            setCopied(true);
            toast.success(`${what} copied`);
            setTimeout(() => setCopied(false), 1500);
          } catch {
            toast.error("Could not copy. Select it and copy it instead.");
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
      <Skeleton className="h-52 w-full rounded-[2rem]" />
      <div className="grid grid-cols-4 gap-2">
        {[0, 1, 2, 3].map((i) => (
          <Skeleton key={i} className="mx-auto size-15 rounded-full" />
        ))}
      </div>
      <Skeleton className="h-[4.5rem] w-full rounded-2xl" />
      <Skeleton className="h-48 w-full rounded-2xl" />
    </div>
  );
}

