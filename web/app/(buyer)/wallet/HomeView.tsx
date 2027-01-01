"use client";

import { ArrowDownLeft, ChevronRight, CreditCard, Plus, QrCode, RefreshCw, Scan, Send } from "@/components/icons";
import { lazily } from "@/components/app/lazily";
import { InstallCard } from "@/components/app/InstallCard";
import { ActivityRow, EmptyActivity } from "@/components/buyer/ActivityList";
import { brandName } from "@/components/buyer/CardBrand";
import { PrepaidShops } from "@/components/deals/PrepaidShops";
import { LeatherWallet } from "@/components/wallet/LeatherWallet";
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
import { holderName, personLabel, recentPeople } from "@/lib/insights";
import { formatMoney } from "@/lib/money";
import { askProgress, sum } from "@/lib/split";
import { cn } from "@/lib/utils";
import { FirstVisit } from "./FirstVisit";
import { BankNews, type TopUpStart } from "./BankNews";
import { balanceType } from "./LastKnown";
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
] as const;

// The leather wallet with the shops and the balance, then everything else as rows on the burgundy: no boxes.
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
    <div className="on-paper lg:grid lg:grid-cols-[28.75rem_minmax(0,1fr)] lg:grid-rows-[auto_1fr] lg:gap-x-18 lg:gap-y-12">
      <div {...place(0, "-mx-1.5 lg:mx-0")}>
        <LeatherWallet rewards={rewards} holder={email ? holderName(email) : "Guest"} onScan={() => onSheet("scan")}>
          <section aria-label="Balance">
            <Balance wallet={wallet} staleSince={staleSince} email={email} refreshing={refreshing} onRefresh={onRefresh} onFunds={() => onSheet("funds")} />
            <Button size="xl" className="mt-4 h-15 w-full text-xl tracking-tight shadow-[inset_0_1px_#fff9,0_12px_22px_-10px_#0d0106]" onClick={() => onSheet("scan")}>
              <Scan className="size-6.5" /> Scan to pay
            </Button>
            {/* The sheets load when a pointer or focus first comes near, so the first tap opens at once. */}
            <div className="mt-4 flex justify-between big-text:grid big-text:grid-cols-2 big-text:gap-2" onPointerEnter={onWarm} onPointerDown={onWarm} onFocus={onWarm}>
              {ACTIONS.map(({ sheet, icon, label }) => (
                <QuickAction key={sheet} icon={icon} label={label} onClick={() => onSheet(sheet)} />
              ))}
            </div>
          </section>
        </LeatherWallet>
      </div>

      {/* One column on a phone, in the order the classes give; on a wide screen, what moves is on the right and what is kept sits under the wallet. */}
      <div className="max-lg:mt-10 max-lg:flex max-lg:flex-col max-lg:gap-11 max-lg:pb-10 lg:contents">
        <div className="contents lg:col-start-2 lg:row-span-2 lg:row-start-1 lg:flex lg:flex-col lg:gap-14 lg:self-start lg:pt-2">
          <div {...place(2, "order-1 empty:hidden")}>
            <Between requests={requests} wallet={payable} onPaid={onPaid} onShort={onShort} onAll={() => go("requests")} />
          </div>
          <div {...place(2, "order-1 empty:hidden")}>
            <BankNews bank={bank} entries={history.entries} onTopUp={onTopUp} />
          </div>
          {rewards.length === 0 && recent.every((entry) => !entry.merchantName) && (
            <div {...place(2, "order-1")}>
              <FirstVisit />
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
        </div>
        <div className="contents lg:flex lg:flex-col lg:gap-12 lg:px-4">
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
          <span className="bg-primary/5 grid size-10 shrink-0 place-items-center rounded-full">{front ? <CreditCard className="size-5" aria-hidden /> : <Plus className="size-5" aria-hidden />}</span>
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

// The point of the page: one number, as large as the leather allows. Its digits roll when it changes.
function Balance({
  wallet,
  staleSince,
  email,
  refreshing,
  onRefresh,
  onFunds,
}: {
  wallet: Wallet;
  staleSince: number | null;
  email: string | null;
  refreshing: boolean;
  onRefresh: () => void;
  onFunds: () => void;
}) {
  const quiet = "text-[#f3cfd9] hover:bg-white/10 hover:text-white dark:hover:bg-white/10";
  return (
    <div className="min-w-0">
      <div className="flex min-h-9 items-center gap-1 text-[0.95rem] text-[#f3cfd9]">
        <p>{staleSince ? `Last known balance, ${asOf(staleSince)}` : "Available balance"}</p>
        <Button variant="ghost" size="icon" className={quiet} aria-label="Refresh balance" disabled={refreshing} onClick={onRefresh}>
          <RefreshCw className={refreshing ? "animate-spin" : undefined} />
        </Button>
        <Button variant="ghost" size="sm" className={cn(quiet, "-mr-3 ml-auto underline decoration-white/40 underline-offset-4")} onClick={onFunds}>
          Test funds
        </Button>
      </div>
      <RollingMoney amount={wallet.available} testId="wallet-balance" className={cn(balanceType(wallet.available), staleSince && "text-white/70")} />
      <p className="mt-1.5 truncate text-sm text-[#f3cfd9]">
        {wallet.currency} test money · {email ?? "Guest"}
      </p>
    </div>
  );
}

// An action pressed into the leather, its label underneath.
function QuickAction({ icon: Icon, label, ...props }: { icon: typeof Plus; label: string } & React.ComponentProps<"button">) {
  return (
    <button
      type="button"
      className="group flex min-w-16 flex-col items-center gap-1.5 rounded-2xl text-sm font-medium whitespace-nowrap outline-none focus-visible:ring-[3px] focus-visible:ring-[#f59db4]"
      {...props}
    >
      <span className="grid size-13 place-items-center rounded-[1.05rem] bg-[#1f030d80] shadow-[inset_0_1px_#ffffff40] transition-[background-color,scale] duration-150 group-hover:bg-[#1f030db3] group-active:scale-95 motion-reduce:transition-none">
        <Icon className="size-6" aria-hidden />
      </span>
      {label}
    </button>
  );
}
