"use client";

import { lazily, PartMissing, SheetMissing } from "@/components/app/lazily";
import { ArtIcon } from "@/components/art-icons";
import { RefreshCw } from "@/components/icons";
import Image from "next/image";
import { useCallback, useEffect, useMemo, useState, useSyncExternalStore } from "react";
import { toast } from "sonner";
import { SignInCard } from "@/components/buyer/SignInCard";
import { WalletNav, useWalletView, type WalletView } from "@/components/buyer/WalletNav";
import { Afresh } from "@/components/shell/Afresh";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import type { MoneyRequest } from "@/graphql/requests";
import { REWARDS_QUERY, type RewardsData, type ShopReward } from "@/graphql/rewards";
import { WALLET_QUERY, type ActivityEntry, type Wallet, type WalletData } from "@/graphql/wallet";
import { markSignedIn, markSignedOut, signedInMark, signOut } from "@/lib/buyerSession";
import { GraphQLRequestError, graphql } from "@/lib/graphql";
import { sendable } from "@/lib/bank";
import { recentPeople } from "@/lib/insights";
import { formatMoney } from "@/lib/money";
import { shortfall } from "@/lib/split";
import type { TopUpStart } from "./BankNews";
import { lastBalance, rememberBalance, type LastBalance } from "@/lib/app/lastBalance";
import { useFreshOnReturn } from "@/lib/app/fresh";
import { LeatherWallet } from "@/components/wallet/LeatherWallet";
import { LastKnown } from "./LastKnown";
import { ActivityView } from "./ActivityView";
import { HomeView } from "./HomeView";
import { usePrepaid } from "./usePrepaid";
import { useSubscriptions } from "./useSubscriptions";
import { useBank } from "./useBank";
import { useHistory } from "./useHistory";
import type { RequestDraft } from "./RequestDialog";
import { useRequests } from "./useRequests";
import { useSavedCards } from "./useSavedCards";
import { useSavings } from "./useSavings";
import { NOW, type When } from "./WhenField";
import { isoDay } from "@/lib/schedules";

type State =
  | { kind: "loading" }
  | { kind: "signedOut" }
  | { kind: "failed"; message: string }
  // at: when the balance was true. stale: a later look got no answer, so it may not be any more.
  | { kind: "ready"; buyerId: string; email: string | null; wallet: Wallet; recent: ActivityEntry[]; rewards: ShopReward[]; at: number; stale: boolean };

type Ready = Extract<State, { kind: "ready" }>;

export type SheetName = "funds" | "topup" | "send" | "receive" | "receipt" | "request" | "scan";

// The sheets are not part of the first screen, so their code arrives on its own.
const sheets = () => import("./WalletDialogs");
const topUp = () => import("./TopUpDialog");
const request = () => import("./RequestDialog");
const viewPart = { loading: <Skeleton className="h-96 rounded-3xl" />, missing: PartMissing };
const RequestDialog = lazily(() => request().then((m) => m.RequestDialog), { missing: SheetMissing });
const RequestsView = lazily(() => import("./RequestsView").then((m) => m.RequestsView), viewPart);
const AddFundsDialog = lazily(() => sheets().then((m) => m.AddFundsDialog), { missing: SheetMissing });
const SendMoneyDialog = lazily(() => sheets().then((m) => m.SendMoneyDialog), { missing: SheetMissing });
const ReceiveDialog = lazily(() => sheets().then((m) => m.ReceiveDialog), { missing: SheetMissing });
const TopUpDialog = lazily(() => topUp().then((m) => m.TopUpDialog), { missing: SheetMissing });
const Scanner = lazily(() => import("@/components/app/Scanner").then((m) => m.Scanner), { missing: SheetMissing });
const ReceiptDialog = lazily(() => import("./ReceiptDialog").then((m) => m.ReceiptDialog), { missing: SheetMissing });
const CardsView = lazily(() => import("./CardsView").then((m) => m.CardsView), viewPart);
const PotsView = lazily(() => import("./PotsView").then((m) => m.PotsView), viewPart);
const PlannedView = lazily(() => import("./PlannedView").then((m) => m.PlannedView), viewPart);
const SpendingView = lazily(() => import("./SpendingView").then((m) => m.SpendingView), viewPart);
const StatementsView = lazily(() => import("./StatementsView").then((m) => m.StatementsView), viewPart);
const AccountView = lazily(() => import("./AccountView").then((m) => m.AccountView), viewPart);
const warm = () => {
  // A failed early load is not an error: opening the sheet asks again.
  sheets().catch(() => {});
  topUp().catch(() => {});
  request().catch(() => {});
};

// The same object while nothing changed, so the opening screen settles; never one from another sign-in.
const noChanges = () => () => {};
let opened: LastBalance | null = null;
const kept = () => {
  const now = lastBalance(signedInMark());
  if (now?.at !== opened?.at || now?.available.amountMinor !== opened?.available.amountMinor) opened = now;
  return opened;
};

export function WalletHome() {
  const [state, setState] = useState<State>({ kind: "loading" });
  const [refreshing, setRefreshing] = useState(false);
  const [view, go] = useWalletView();

  const [version, setVersion] = useState(0);
  const reload = useCallback(() => setVersion((v) => v + 1), []);

  // Money moved, or someone else signed in, outside this page.
  useEffect(() => {
    window.addEventListener("jwallet:changed", reload);
    return () => window.removeEventListener("jwallet:changed", reload);
  }, [reload]);

  useFreshOnReturn(reload);

  useEffect(() => {
    const controller = new AbortController();
    const { signal } = controller;
    // Rewards lead the page, so it waits for both. The wallet opens without them when they cannot be had.
    Promise.all([
      graphql<WalletData, { currency: string }>(WALLET_QUERY, { currency: "USD" }, { signal }),
      graphql<RewardsData>(REWARDS_QUERY, {}, { signal }).then(
        ({ viewer }) => viewer?.rewards ?? [],
        () => null,
      ),
    ])
      .then(([{ viewer }, rewards]) => {
        if (!viewer) return setState({ kind: "signedOut" });
        if (!signedInMark()) markSignedIn();
        const { activity, ...wallet } = viewer.wallet;
        setState((now) => ({
          kind: "ready",
          buyerId: viewer.id,
          email: viewer.email,
          wallet,
          recent: activity.entries,
          rewards: rewards ?? (now.kind === "ready" && now.buyerId === viewer.id ? now.rewards : []),
          at: Date.now(),
          stale: false,
        }));
        rememberBalance(wallet.available, signedInMark());
      })
      .catch((error: unknown) => {
        if (controller.signal.aborted) return;
        if (error instanceof GraphQLRequestError && error.code === "UNAUTHENTICATED") {
          markSignedOut();
          return setState({ kind: "signedOut" });
        }
        const message = error instanceof Error ? error.message : "Something went wrong.";
        // What is on the screen stays, marked with its time: an old balance that says so beats none.
        setState((now) => (now.kind === "ready" ? { ...now, stale: true } : { kind: "failed", message }));
      })
      .finally(() => setRefreshing(false));
    return () => controller.abort();
  }, [version]);

  if (state.kind === "loading") return <Opening />;
  if (state.kind === "signedOut") {
    return (
      <>
        <div aria-hidden className="bg-background fixed inset-0 -z-10" />
        <div className="mx-auto max-w-lg lg:grid lg:max-w-none lg:grid-cols-[minmax(0,1.1fr)_minmax(0,1fr)] lg:items-center lg:gap-x-18 lg:pt-4">
          <div className="bg-shelf relative -mx-4 -mt-4 aspect-[2/1] overflow-hidden sm:mx-0 sm:mt-0 sm:rounded-[1.75rem] lg:aspect-[5/6]">
            <Image src="/art/photos/stamps.webp" alt="" fill preload sizes="(min-width: 64rem) 30rem, 100vw" className="object-cover object-[92%_50%]" />
          </div>
          <div className="rise-in pt-8 pb-8 lg:py-0">
            <h1 className="font-display text-[2.75rem] leading-[0.92] md:text-[3.75rem]">
              Pay as usual.
              <br />
              Get one free.
            </h1>
            <p className="text-muted-foreground mt-4 mb-9 max-w-sm text-pretty">Stamps and cash back from every jwallet shop, in one place on your phone. Test money only.</p>
            <SignInCard plain title="Open your wallet" onSignedIn={reload} />
          </div>
        </div>
      </>
    );
  }
  if (state.kind === "failed") {
    const kept = lastBalance(signedInMark());
    if (kept) {
      return (
        <div className="mx-auto max-w-lg">
          <h1 className="sr-only">Wallet</h1>
          <div className="bg-brand stitched @container rounded-[1.75rem] p-7">
            <LastKnown balance={kept} waiting={false} />
          </div>
          <p role="alert" className="text-muted-foreground mt-6 px-4 text-center text-pretty">
            {state.message} You can pay, send and see your activity once you are connected.
          </p>
          <Button size="xl" variant="outline" className="mt-5 w-full" onClick={reload}>
            <RefreshCw /> Try again
          </Button>
        </div>
      );
    }
    return (
      <div role="alert" className="mx-auto flex max-w-md flex-col items-center px-6 py-12 text-center">
        <ArtIcon name="wallet" className="mb-5 size-40" />
        <h1 className="font-display text-[2.35rem] leading-[0.94] text-balance">Could not load your wallet</h1>
        <p className="text-muted-foreground mt-3 max-w-xs text-pretty">{state.message}</p>
        <Button size="lg" className="mt-6" onClick={reload}>
          <RefreshCw /> Try again
        </Button>
      </div>
    );
  }

  return (
    <SignedIn
      key={state.buyerId}
      state={state}
      version={version}
      refreshing={refreshing}
      onRefresh={() => {
        setRefreshing(true);
        reload();
      }}
      onMoved={(wallet) => {
        // A move returns the new balance at once; the statement catches up on reload.
        rememberBalance(wallet.available, signedInMark());
        setState({ ...state, wallet, at: Date.now(), stale: false });
        reload();
      }}
      onSignOut={async () => {
        try {
          await signOut();
        } catch {
          toast.error("Could not sign you out. Check your connection and try again.");
          return;
        }
        go("home");
        setState({ kind: "signedOut" });
      }}
      view={view}
      go={go}
    />
  );
}

function SignedIn({
  state,
  version,
  refreshing,
  onRefresh,
  onMoved,
  onSignOut,
  view,
  go,
}: {
  state: Ready;
  version: number;
  refreshing: boolean;
  onRefresh: () => void;
  onMoved: (wallet: Wallet) => void;
  onSignOut: () => void;
  view: WalletView;
  go: (view: WalletView) => void;
}) {
  const { buyerId, email, wallet, recent, rewards } = state;
  const history = useHistory(wallet.currency, version);
  const prepaid = usePrepaid(version);
  const subscriptions = useSubscriptions(version);
  const requests = useRequests(version);
  const saved = useSavedCards(email !== null);
  const savings = useSavings(wallet.currency, version);
  const bank = useBank(email !== null, wallet.currency, version);
  const [topUpStart, setTopUpStart] = useState<TopUpStart | null>(null);
  const [sheet, setSheet] = useState<SheetName | null>(null);
  // Once opened a sheet stays mounted, so a retry after a lost connection still knows which payment it was making.
  const [seen, setSeen] = useState<readonly SheetName[]>([]);
  const [sendTo, setSendTo] = useState("");
  const [sendWhen, setSendWhen] = useState<When>(NOW);
  const [receipt, setReceipt] = useState<ActivityEntry | null>(null);

  // Each draft gets a fresh sheet, and each shortfall a fresh top-up.
  const [draft, setDraft] = useState<{ id: number; draft: RequestDraft }>({ id: 0, draft: {} });

  const show = (name: SheetName) => {
    setSeen((names) => (names.includes(name) ? names : [...names, name]));
    setSheet(name);
  };
  const topUpFrom = (start: TopUpStart | null) => {
    setTopUpStart(start);
    show("topup");
  };
  const send = (to: string) => {
    setSendTo(to);
    setSendWhen(NOW);
    show("send");
  };
  const planNew = () => {
    setSendWhen({ every: "MONTH", on: isoDay(new Date()), note: "" });
    show("send");
  };
  const openReceipt = (entry: ActivityEntry) => {
    setReceipt(entry);
    show("receipt");
  };
  const ask = (next?: RequestDraft) => {
    if (next) setDraft(({ id }) => ({ id: id + 1, draft: next }));
    show("request");
  };
  const split = (entry: ActivityEntry) => {
    const amount = formatMoney({ ...entry.amount, amountMinor: entry.amount.amountMinor.replace("-", "") }).replace(/[^\d.]/g, "");
    ask({ amount, note: (entry.orderReference ?? "").slice(0, 80), order: { id: entry.orderId!, shop: entry.merchantName ?? "this payment" } });
  };
  // What requests can be paid with: not the money still on its way from a bank.
  const payable = { ...wallet, available: sendable(wallet.available, bank.bank) };
  const topUpFor = ({ amount }: MoneyRequest) => {
    // By card: money ahead of the bank cannot be sent to people.
    topUpFrom({ from: "card", amount: shortfall(payable.available, amount) });
  };
  const paid = (after: Wallet, { id }: MoneyRequest) => {
    requests.drop(id);
    onMoved(after);
  };
  // The app icon's shortcuts open a sheet: /wallet?open=scan. Once, so a reload does not open it again.
  useEffect(() => {
    const url = new URL(window.location.href);
    const wanted = url.searchParams.get("open");
    if (wanted !== "scan" && wanted !== "send" && wanted !== "request") return;
    url.searchParams.delete("open");
    window.history.replaceState(null, "", url);
    // eslint-disable-next-line react-hooks/set-state-in-effect
    show(wanted);
  }, []);
  // Once a day jwallet hears that notifications are still wanted here. Nothing on the page waits for it.
  useEffect(() => {
    const timer = setTimeout(() => {
      Promise.all([import("@/lib/app/push"), import("@/lib/buyer/push")])
        .then(([{ keepPushFresh }, { buyerPush }]) => keepPushFresh(buyerPush, buyerId))
        .catch(() => {});
    }, 3_000);
    return () => clearTimeout(timer);
  }, [buyerId]);
  const sheetProps = (name: SheetName) => ({
    open: sheet === name,
    onOpenChange: (open: boolean) => setSheet((now) => (open ? name : now === name ? null : now)),
  });
  const people = useMemo(() => recentPeople(history.entries ?? [], 4), [history.entries]);

  return (
    <div className="pb-24 md:pb-10">
      {view === "home" && <h1 className="sr-only">Wallet</h1>}
      <WalletNav view={view} onChange={go} onScan={() => show("scan")} />
      {/* The leather lies on a pale ground. Where there is none, the page is white. */}
      {view !== "home" && view !== "cards" && <div aria-hidden className="bg-background fixed inset-0 -z-10" />}
      <div key={view} className="view-in on-paper mx-auto max-w-lg lg:max-w-none">
        {view === "home" && (
          <HomeView
            buyerId={buyerId}
            wallet={wallet}
            payable={payable}
            staleSince={state.stale ? state.at : null}
            email={email}
            recent={recent}
            history={history}
            requests={requests}
            cards={saved.failed ? [] : saved.cards}
            rewards={rewards}
            prepaid={prepaid}
            savings={savings.savings}
            subscriptions={subscriptions}
            schedules={savings.schedules}
            refreshing={refreshing}
            onRefresh={onRefresh}
            bank={bank.bank}
            onSheet={(name) => (name === "topup" ? topUpFrom(null) : name === "send" ? send(sendTo) : show(name))}
            onTopUp={topUpFrom}
            onWarm={warm}
            onSend={send}
            onReceipt={openReceipt}
            onPaid={paid}
            onShort={topUpFor}
            go={go}
          />
        )}
        {view === "requests" && (
          <RequestsView buyerId={email && buyerId} requests={requests} wallet={payable} onRequest={ask} onPaid={paid} onShort={topUpFor} onRetry={onRefresh} />
        )}
        {view === "pots" && <PotsView savings={savings} wallet={payable} onMoved={onMoved} onRetry={onRefresh} />}
        {view === "planned" && (
          <PlannedView schedules={savings.schedules} failed={savings.failed} currency={wallet.currency} onChanged={onRefresh} onNew={planNew} />
        )}
        {view === "spending" && <SpendingView currency={wallet.currency} version={version} />}
        {view === "activity" && (
          // Searches are for now, and not for the next visit.
          <Afresh>
            <ActivityView history={history} currency={wallet.currency} version={version} onOpen={openReceipt} onStatements={() => go("statements")} onSpending={() => go("spending")} />
          </Afresh>
        )}
        {view === "statements" && <StatementsView currency={wallet.currency} version={version} />}
        {view === "cards" && <CardsView hasAccount={email !== null} saved={saved} bank={bank} onBankChanged={onRefresh} />}
        {view === "account" && <AccountView buyerId={buyerId} email={email} onSignOut={onSignOut} />}
      </div>
      {seen.includes("funds") && <AddFundsDialog wallet={wallet} onDone={onMoved} {...sheetProps("funds")} />}
      {seen.includes("topup") && (
        <TopUpDialog buyerId={buyerId} wallet={wallet} bank={bank.bank} start={topUpStart} onDone={onMoved} onChanged={onRefresh} {...sheetProps("topup")} />
      )}
      {seen.includes("send") && (
        <SendMoneyDialog
          buyerId={buyerId}
          email={email}
          wallet={wallet}
          bank={bank.bank}
          onDone={onMoved}
          onPlanned={() => {
            onRefresh();
            go("planned");
          }}
          when={sendWhen}
          onWhen={setSendWhen}
          to={sendTo}
          onTo={setSendTo}
          people={people}
          {...sheetProps("send")}
        />
      )}
      {seen.includes("request") && (
        <RequestDialog
          key={draft.id}
          email={email}
          currency={wallet.currency}
          draft={draft.draft}
          people={people}
          onAsked={(asked) => {
            requests.put(asked);
            setDraft(({ id }) => ({ id: id + 1, draft: {} }));
            go("requests");
          }}
          {...sheetProps("request")}
        />
      )}
      {seen.includes("receive") && <ReceiveDialog buyerId={buyerId} email={email} {...sheetProps("receive")} />}
      {seen.includes("scan") && <Scanner {...sheetProps("scan")} />}
      {receipt && <ReceiptDialog key={receipt.id} entry={receipt} onSendAgain={send} onSplit={split} {...sheetProps("receipt")} />}
    </div>
  );
}

// The app opening. A phone that has been here before shows its last balance while the real one is on its way.
function Opening() {
  const balance = useSyncExternalStore(noChanges, kept, () => null);
  return <WalletSkeleton top={balance && <LastKnown balance={balance} />} />;
}

// The same blocks the home view fills, so nothing jumps when the money arrives.
function WalletSkeleton({ top }: { top: React.ReactNode }) {
  return (
    <div aria-busy="true" aria-label="Loading wallet">
      <div className="mb-5 hidden h-14 border-b md:block" />
      <div className="mx-auto max-w-lg lg:grid lg:max-w-none lg:grid-cols-[28.75rem_minmax(0,1fr)] lg:gap-x-18">
        <div className="-mx-1.5 lg:mx-0">
          <LeatherWallet rewards={null} holder={null}>
            <div className="min-h-[calc(3.6rem+16.6cqw)]">{top || <span className="mt-9 block h-[16.6cqw] w-3/5 animate-pulse rounded-2xl bg-white/12 motion-reduce:animate-none" />}</div>
            <span className="mt-4 block h-15 rounded-full bg-white/12" />
          </LeatherWallet>
          <div className="mt-6 grid grid-cols-4 gap-2 px-1.5 lg:px-0 big-text:grid-cols-2">
            {[0, 1, 2, 3].map((i) => (
              <span key={i} className="bg-card block h-21 rounded-2xl ring-1 ring-foreground/10" />
            ))}
          </div>
        </div>
        <Skeleton className="mt-10 h-96 rounded-3xl lg:mt-2" />
      </div>
    </div>
  );
}
