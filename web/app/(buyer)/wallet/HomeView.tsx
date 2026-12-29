"use client";

import { ArrowDownLeft, ChevronRight, CreditCard, Plus, QrCode, RefreshCw, Send } from "@/components/icons";
import { lazily } from "@/components/app/lazily";
import { InstallCard } from "@/components/app/InstallCard";
import { ActivityRow, EmptyActivity } from "@/components/buyer/ActivityList";
import { PocketPreview } from "@/components/buyer/Pocket";
import { PrepaidShops } from "@/components/deals/PrepaidShops";
import { ShopRewards } from "@/components/rewards/ShopRewards";
import { YourSubscriptions } from "@/components/subscriptions/YourSubscriptions";
import { SpendWeek } from "@/components/buyer/SpendWeek";
import type { WalletView } from "@/components/buyer/WalletNav";
import { Coin } from "@/components/brand/Coin";
import { RollingMoney } from "@/components/motion/RollingMoney";
import { Tilt } from "@/components/motion/Tilt";
import { LogoMark } from "@/components/shell/Logo";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import type { BankFunding } from "@/graphql/bank";
import type { SavedCard } from "@/graphql/cards";
import type { MoneyRequest } from "@/graphql/requests";
import type { BuyerShop } from "@/graphql/deals";
import type { ShopReward } from "@/graphql/rewards";
import type { Savings } from "@/graphql/savings";
import type { Subscription } from "@/graphql/subscriptions";
import type { Schedule } from "@/graphql/schedules";
import type { ActivityEntry, Wallet } from "@/graphql/wallet";
import { asOf } from "@/lib/app/lastBalance";
import { personLabel, recentPeople } from "@/lib/insights";
import { formatMoney } from "@/lib/money";
import { askProgress, sum } from "@/lib/split";
import { cn } from "@/lib/utils";
import { FirstVisit } from "./FirstVisit";
import { BankNews, type TopUpStart } from "./BankNews";
import { IncomingRequests } from "./IncomingRequests";
import { PlannedPreview } from "./PlannedPreview";
import { PotsPreview } from "./PotsPreview";
import { LevelRow, Section, TextButton } from "./parts";
import type { SheetName } from "./WalletHome";
import type { History } from "./useHistory";
import type { Requests } from "./useRequests";

const AppSuggestion = lazily(() => import("./Suggestion").then((m) => m.AppSuggestion));

const place = (i: number, className?: string) => ({ className: cn("rise-in", className), style: { "--i": i } as React.CSSProperties });

// Rewards lead. Below them, one column on a phone in the order the classes give; two columns on a wide screen, money on the left, history on the right.
export function HomeView({
  buyerId,
  wallet,
  payable,
  staleSince,
  email,
  recent,
  history,
  requests,
  cards,
  rewards,
  prepaid,
  savings,
  subscriptions,
  schedules,
  bank,
  refreshing,
  onRefresh,
  onSheet,
  onTopUp,
  onWarm,
  onSend,
  onReceipt,
  onPaid,
  onShort,
  go,
}: {
  buyerId: string;
  wallet: Wallet;
  // The same wallet with only what can be sent to people.
  payable: Wallet;
  // When the balance was last true, once a newer one could not be had.
  staleSince: number | null;
  email: string | null;
  recent: ActivityEntry[];
  history: History;
  requests: Requests;
  cards: SavedCard[] | null;
  rewards: ShopReward[];
  prepaid: BuyerShop[] | null;
  savings: Savings | null;
  subscriptions: Subscription[] | null;
  schedules: Schedule[] | null;
  bank: BankFunding | null;
  refreshing: boolean;
  onRefresh: () => void;
  onSheet: (sheet: SheetName) => void;
  onTopUp: (start: TopUpStart) => void;
  onWarm: () => void;
  onSend: (email: string) => void;
  onReceipt: (entry: ActivityEntry) => void;
  onPaid: (wallet: Wallet, request: MoneyRequest) => void;
  onShort: (request: MoneyRequest) => void;
  go: (view: WalletView) => void;
}) {
  const actions = [
    { sheet: "funds", icon: Plus, label: "Test funds" },
    { sheet: "topup", icon: CreditCard, label: "Top up" },
    { sheet: "send", icon: Send, label: "Send" },
    { sheet: "request", icon: ArrowDownLeft, label: "Request" },
    { sheet: "receive", icon: QrCode, label: "Receive" },
  ] as const;
  const between = <Between requests={requests} wallet={payable} onPaid={onPaid} onShort={onShort} onAll={() => go("requests")} />;
  return (
    <div className="flex flex-col gap-7 lg:grid lg:grid-cols-[minmax(0,25rem)_minmax(0,1fr)] lg:items-start lg:gap-10">
      {rewards.length > 0 && (
        <div {...place(0, "min-w-0 lg:col-span-2")}>
          <ShopRewards rewards={rewards} />
        </div>
      )}
      <div className="contents lg:flex lg:flex-col lg:gap-7">
        <section {...place(0, "order-1 space-y-5")} aria-label="Balance">
          <BalanceCard wallet={wallet} staleSince={staleSince} email={email} refreshing={refreshing} onRefresh={onRefresh} />
          {/* The sheets load when a pointer or focus first comes near, so the first tap opens at once. */}
          <div className="grid grid-cols-5 gap-1 big-text:grid-cols-2 big-text:gap-2" onPointerEnter={onWarm} onPointerDown={onWarm} onFocus={onWarm}>
            {actions.map(({ sheet, icon, label }, i) => (
              <QuickAction key={sheet} icon={icon} label={label} primary={i === 0} onClick={() => onSheet(sheet)} />
            ))}
          </div>
        </section>
        <div {...place(1, "order-2 empty:hidden")}>
          <BankNews bank={bank} entries={history.entries} onTopUp={onTopUp} />
        </div>
        <div {...place(1, "order-3")}>
          <People history={history} onSend={onSend} onNew={() => onSheet("send")} />
        </div>
        {prepaid && prepaid.length > 0 && (
          <div {...place(2, "order-4")}>
            <PrepaidShops shops={prepaid} />
          </div>
        )}
        {subscriptions && subscriptions.length > 0 && (
          <div {...place(2, "order-4")}>
            <YourSubscriptions subscriptions={subscriptions} />
          </div>
        )}
        {rewards.length === 0 && recent.every((entry) => !entry.merchantName) && (
          <div {...place(2, "order-3")}>
            <FirstVisit onScan={() => onSheet("scan")} />
          </div>
        )}
        {schedules && schedules.length > 0 && (
          <div {...place(3, "order-5")}>
            <PlannedPreview schedules={schedules} onAll={() => go("planned")} />
          </div>
        )}
        {savings && (
          <div {...place(3, "order-6")}>
            <PotsPreview savings={savings} onAll={() => go("pots")} />
          </div>
        )}
        <div {...place(3, "order-6")}>
          <Section title="Cards" action={<TextButton onClick={() => go("cards")}>Manage</TextButton>}>
            <PocketPreview cards={cards} note={email ? "Add a card" : "Sign in to save cards"} onOpen={() => go("cards")} />
          </Section>
        </div>
        <div {...place(4, "order-7")}>
          <LevelRow />
        </div>
      </div>
      <div className="contents lg:flex lg:flex-col lg:gap-7">
        <div className="rise-in order-2 empty:hidden">{between}</div>
        {recent.length > 0 && (
          <div className="order-2 empty:hidden">
            <InstallCard title="Keep jwallet on your phone">Opens in a tap, with your balance and the scanner ready.</InstallCard>
            {email && <AppSuggestion buyerId={buyerId} />}
          </div>
        )}
        {!(history.failed && !history.entries) && (
          <div {...place(2, "order-4")}>
            <SpendWeek entries={history.entries} hasOlder={history.hasOlder} currency={wallet.currency} onMonths={() => go("spending")} />
          </div>
        )}
        <div {...place(3, "order-5")}>
          <Section
            title="Recent activity"
            action={recent.length > 0 ? <TextButton onClick={() => go("activity")}>See all</TextButton> : null}
          >
            {recent.length === 0 ? (
              <EmptyActivity />
            ) : (
              <ul className="surface divide-y px-4" data-testid="recent-activity">
                {recent.map((entry, i) => (
                  <ActivityRow key={entry.id} entry={entry} onOpen={onReceipt} withDay i={i} />
                ))}
              </ul>
            )}
          </Section>
        </div>
      </div>
    </div>
  );
}

// What is open between the buyer and other people: requests to pay, and what is still to come in. Nothing when all is settled.
function Between({
  requests: { incoming, asks },
  wallet,
  onPaid,
  onShort,
  onAll,
}: {
  requests: Requests;
  wallet: Wallet;
  onPaid: (wallet: Wallet, request: MoneyRequest) => void;
  onShort: (request: MoneyRequest) => void;
  onAll: () => void;
}) {
  const open = (asks ?? []).filter((ask) => ask.total.currency === wallet.currency).map(askProgress);
  const waiting = open.reduce((count, ask) => count + ask.waiting, 0);
  const owed = sum(open.map((ask) => BigInt(ask.owed.amountMinor)));
  if (!incoming?.length && waiting === 0) return null;
  return (
    <Section title="Requests" action={<TextButton onClick={onAll}>See all</TextButton>}>
      {incoming && incoming.length > 0 && <IncomingRequests requests={incoming.slice(0, 3)} wallet={wallet} onPaid={onPaid} onShort={onShort} />}
      {waiting > 0 && (
        <button
          type="button"
          onClick={onAll}
          data-testid="owed"
          className="surface pressable hover:bg-accent/40 focus-visible:ring-ring/50 flex min-h-14 w-full items-center gap-3 px-4 py-3 text-left text-sm outline-none focus-visible:ring-[3px]"
        >
          <span className="min-w-0 flex-1">
            {waiting === 1 ? "1 person owes" : `${waiting} people owe`} you{" "}
            <span className="tabular font-semibold">{formatMoney({ amountMinor: owed.toString(), currency: wallet.currency })}</span>
          </span>
          <ChevronRight className="text-muted-foreground size-5 shrink-0" aria-hidden />
        </button>
      )}
    </Section>
  );
}

// People you already moved money with, one tap from sending again.
function People({ history, onSend, onNew }: { history: History; onSend: (email: string) => void; onNew: () => void }) {
  const face = "pressable focus-visible:ring-ring/50 relative flex w-16 shrink-0 flex-col items-center gap-2 rounded-xl text-xs font-medium outline-none focus-visible:ring-[3px]";
  if (!history.entries && !history.failed) return <Skeleton className="h-20 rounded-2xl" />;
  const people = recentPeople(history.entries ?? []);
  return (
    <section aria-label="Send to" className="-mx-4 flex h-20 items-start gap-2 overflow-x-auto px-4 pt-1 [scrollbar-width:none]">
      <button type="button" onClick={onNew} className={face}>
        <span className="border-foreground/30 grid size-12 place-items-center rounded-full border-[1.5px] border-dashed">
          <Plus className="size-5" aria-hidden />
        </span>
        New
      </button>
      {people.map((email) => (
        <button key={email} type="button" onClick={() => onSend(email)} className={face}>
          <Coin name={email} className="size-12 text-lg" />
          <span className="sr-only">Send to {email}</span>
          <span className="w-full truncate text-center" title={email} aria-hidden>
            {personLabel(email, people)}
          </span>
        </button>
      ))}
      {people.length === 0 && <p className="text-muted-foreground self-center pb-5 pl-2 text-sm">People you send money to wait here for next time.</p>}
    </section>
  );
}

// The hero: the balance on engraved graphite. It leans toward the pointer and its digits roll when it changes.
function BalanceCard({
  wallet,
  staleSince,
  email,
  refreshing,
  onRefresh,
}: {
  wallet: Wallet;
  staleSince: number | null;
  email: string | null;
  refreshing: boolean;
  onRefresh: () => void;
}) {
  return (
    <Tilt className="bg-brand ring-foil sheen relative isolate overflow-hidden rounded-[2rem] px-6 pt-5 pb-6 text-white">
      <div className="flex items-center justify-between">
        <p className="flex items-center gap-2 text-sm font-medium text-white/80">
          <LogoMark className="size-6 shadow-md" /> {staleSince ? `Last known balance, ${asOf(staleSince)}` : "Available balance"}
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
      <RollingMoney
        amount={wallet.available}
        testId="wallet-balance"
        className="mt-6 text-[3.1rem] big-text:text-[12vw] leading-none font-semibold tracking-[-0.035em]"
      />
      <div className="mt-7 flex items-center gap-2 text-sm text-white/80 big-text:flex-wrap">
        <span className="bg-gold/90 text-gold-foreground rounded-full px-2.5 py-0.5 font-semibold whitespace-nowrap">{wallet.currency}</span>
        <span className="rounded-full bg-white/12 px-2.5 py-0.5 whitespace-nowrap backdrop-blur">Test money</span>
        <span className="ml-auto truncate font-mono text-xs tracking-wide text-white/70">{email ?? "Guest"}</span>
      </div>
    </Tilt>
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
      className="pressable focus-visible:ring-ring/50 group flex flex-col items-center gap-2 rounded-xl py-1 text-xs font-medium whitespace-nowrap sm:text-[0.8rem] outline-none focus-visible:ring-[3px]"
      {...props}
    >
      <span
        className={cn(
          "grid aspect-square w-full max-w-14 place-items-center sm:max-w-15 rounded-full transition-transform duration-200 group-hover:-translate-y-0.5",
          primary
            ? "bg-gold text-gold-foreground shadow-[inset_0_1px_0_oklch(1_0_0/0.5),0_10px_24px_-12px_oklch(0_0_0/0.35)]"
            : "bg-vault text-gold shadow-[0_10px_24px_-12px_oklch(0.2_0_0/0.7)] ring-1 ring-white/10",
        )}
      >
        <Icon className="size-6" aria-hidden />
      </span>
      {label}
    </button>
  );
}
