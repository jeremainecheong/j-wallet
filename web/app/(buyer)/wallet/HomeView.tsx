"use client";

import { ArrowDownLeft, ChevronRight, CreditCard, Plus, QrCode, RefreshCw, Send } from "@/components/icons";
import { lazily } from "@/components/app/lazily";
import { InstallCard } from "@/components/app/InstallCard";
import { ActivityRow, EmptyActivity } from "@/components/buyer/ActivityList";
import { brandName } from "@/components/buyer/CardBrand";
import { PrepaidShops } from "@/components/deals/PrepaidShops";
import { ShopRewards } from "@/components/rewards/ShopRewards";
import { YourSubscriptions } from "@/components/subscriptions/YourSubscriptions";
import { SpendWeek } from "@/components/buyer/SpendWeek";
import type { WalletView } from "@/components/buyer/WalletNav";
import { Coin } from "@/components/brand/Coin";
import { RollingMoney } from "@/components/motion/RollingMoney";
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
import { BALANCE_TYPE } from "./LastKnown";
import { IncomingRequests } from "./IncomingRequests";
import { PlannedPreview } from "./PlannedPreview";
import { PotsPreview } from "./PotsPreview";
import { LevelRow, Section, TextButton } from "./parts";
import type { SheetName } from "./WalletHome";
import type { History } from "./useHistory";
import type { Requests } from "./useRequests";

const AppSuggestion = lazily(() => import("./Suggestion").then((m) => m.AppSuggestion));

const place = (i: number, className?: string) => ({ className: cn("rise-in", className), style: { "--i": i } as React.CSSProperties });

const ACTIONS = [
  { sheet: "send", icon: Send, label: "Send" },
  { sheet: "request", icon: ArrowDownLeft, label: "Request" },
  { sheet: "topup", icon: CreditCard, label: "Top up" },
  { sheet: "receive", icon: QrCode, label: "Receive" },
  { sheet: "funds", icon: Plus, label: "Test funds" },
] as const;

// The balance on plain paper, then the shops' coins, then everything else as rows between lines: no boxes.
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
  return (
    <div className="on-paper">
      <section {...place(0, "grid gap-8 lg:grid-cols-[1fr_auto] lg:items-end lg:gap-12")} aria-label="Balance">
        <Balance wallet={wallet} staleSince={staleSince} email={email} refreshing={refreshing} onRefresh={onRefresh} />
        {/* The sheets load when a pointer or focus first comes near, so the first tap opens at once. */}
        <div className="grid grid-cols-5 gap-1 big-text:grid-cols-2 big-text:gap-2 sm:gap-3" onPointerEnter={onWarm} onPointerDown={onWarm} onFocus={onWarm}>
          {ACTIONS.map(({ sheet, icon, label }, i) => (
            <QuickAction key={sheet} icon={icon} label={label} primary={i === 0} onClick={() => onSheet(sheet)} />
          ))}
        </div>
      </section>

      {rewards.length > 0 && (
        <div {...place(1, "mt-14 md:mt-20")}>
          <ShopRewards rewards={rewards} />
        </div>
      )}

      {/* One column on a phone in the order the classes give; on a wide screen, what moves on the left and what is kept on the right. */}
      <div className="mt-14 flex flex-col gap-12 md:mt-20 lg:grid lg:grid-cols-[minmax(0,1fr)_22rem] lg:items-start lg:gap-20">
        <div className="contents lg:flex lg:flex-col lg:gap-14">
          <div {...place(2, "order-1 empty:hidden")}>
            <Between requests={requests} wallet={payable} onPaid={onPaid} onShort={onShort} onAll={() => go("requests")} />
          </div>
          <div {...place(2, "order-1 empty:hidden")}>
            <BankNews bank={bank} entries={history.entries} onTopUp={onTopUp} />
          </div>
          {rewards.length === 0 && recent.every((entry) => !entry.merchantName) && (
            <div {...place(2, "order-1")}>
              <FirstVisit onScan={() => onSheet("scan")} />
            </div>
          )}
          <div {...place(2, "order-2")}>
            <Section title="Recent activity" action={recent.length > 0 ? <TextButton onClick={() => go("activity")}>See all</TextButton> : null}>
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
          {!(history.failed && !history.entries) && (
            <div {...place(3, "order-3")}>
              <SpendWeek entries={history.entries} hasOlder={history.hasOlder} currency={wallet.currency} onMonths={() => go("spending")} />
            </div>
          )}
        </div>
        <div className="contents lg:flex lg:flex-col lg:gap-12">
          {recent.length > 0 && (
            <div className="order-2 empty:hidden">
              <InstallCard title="Keep jwallet on your phone">Opens in a tap, with your balance and the scanner ready.</InstallCard>
              {email && <AppSuggestion buyerId={buyerId} />}
            </div>
          )}
          <div {...place(3, "order-2")}>
            <People history={history} onSend={onSend} onNew={() => onSheet("send")} />
          </div>
          {schedules && schedules.length > 0 && (
            <div {...place(3, "order-4")}>
              <PlannedPreview schedules={schedules} onAll={() => go("planned")} />
            </div>
          )}
          {savings && (
            <div {...place(4, "order-4")}>
              <PotsPreview savings={savings} onAll={() => go("pots")} />
            </div>
          )}
          <div {...place(4, "order-4")}>
            <CardsRow cards={cards} note={email ? "Add a card" : "Sign in to save cards"} onOpen={() => go("cards")} />
          </div>
          {subscriptions && subscriptions.length > 0 && (
            <div {...place(4, "order-5")}>
              <YourSubscriptions subscriptions={subscriptions} />
            </div>
          )}
          {prepaid && prepaid.length > 0 && (
            <div {...place(4, "order-5")}>
              <PrepaidShops shops={prepaid} />
            </div>
          )}
          <div {...place(4, "order-6 empty:hidden")}>
            <LevelRow />
          </div>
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
    <Section title="Send again">
      <div role="group" aria-label="Send to" className="-mx-4 flex h-20 items-start gap-2 overflow-x-auto px-4 pt-1 [scrollbar-width:none]">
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
      </div>
    </Section>
  );
}

// The saved cards as one row, the one checkout picks first by name.
function CardsRow({ cards, note, onOpen }: { cards: SavedCard[] | null; note: string; onOpen: () => void }) {
  const front = cards?.find((card) => card.isDefault) ?? cards?.at(-1);
  return (
    <Section title="Cards">
      {cards === null ? (
        <Skeleton className="h-18 rounded-2xl" />
      ) : (
        <button
          type="button"
          onClick={onOpen}
          data-testid="default-card"
          className="surface pressable hover:bg-accent/40 focus-visible:ring-ring/50 flex min-h-18 w-full items-center gap-3 px-4 py-3.5 text-left text-sm outline-none focus-visible:ring-[3px]"
        >
          <span className="bg-foreground/5 grid size-10 shrink-0 place-items-center rounded-full">{front ? <CreditCard className="size-5" aria-hidden /> : <Plus className="size-5" aria-hidden />}</span>
          <span className="min-w-0 flex-1">
            <span className="block truncate font-medium">{front ? `${brandName(front.brand)} •••• ${front.last4}` : note}</span>
            <span className="text-muted-foreground block truncate">
              {!front ? "Pay in one tap at checkout" : cards.length === 1 ? "Picked first at checkout" : `Picked first at checkout, ${cards.length} cards`}
            </span>
          </span>
          <ChevronRight className="text-muted-foreground size-5 shrink-0" aria-hidden />
        </button>
      )}
    </Section>
  );
}

// The point of the page: one number, as large as the screen allows. Its digits roll when it changes.
function Balance({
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
    <div className="min-w-0">
      <div className="text-muted-foreground flex h-9 items-center gap-1">
        <p>{staleSince ? `Last known balance, ${asOf(staleSince)}` : "Available balance"}</p>
        <Button variant="ghost" size="icon" className="text-muted-foreground" aria-label="Refresh balance" disabled={refreshing} onClick={onRefresh}>
          <RefreshCw className={refreshing ? "animate-spin" : undefined} />
        </Button>
      </div>
      <RollingMoney amount={wallet.available} testId="wallet-balance" className={cn(BALANCE_TYPE, staleSince && "text-muted-foreground")} />
      <p className="text-muted-foreground mt-4 truncate text-sm">
        {wallet.currency} test money · {email ?? "Guest"}
      </p>
    </div>
  );
}

// A round action with its label underneath. The first is the black one.
function QuickAction({
  icon: Icon,
  label,
  primary = false,
  ...props
}: { icon: typeof Plus; label: string; primary?: boolean } & React.ComponentProps<"button">) {
  return (
    <button
      type="button"
      className="pressable focus-visible:ring-ring/50 group flex flex-col items-center gap-2.5 rounded-2xl py-1 text-xs font-medium whitespace-nowrap outline-none focus-visible:ring-[3px] sm:w-19 sm:text-[0.8rem]"
      {...props}
    >
      <span
        className={cn(
          "grid size-14 place-items-center rounded-full transition-colors duration-150",
          primary ? "bg-foreground text-background group-hover:bg-foreground/85" : "bg-foreground/5 group-hover:bg-foreground/10",
        )}
      >
        <Icon className="size-6" aria-hidden />
      </span>
      {label}
    </button>
  );
}
