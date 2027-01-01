"use client";

// Savings pots: all of them, or the one in ?pot=.
import { ArrowLeft, ChevronRight, CircleDollarSign, Loader2, MoreHorizontal, Plus } from "@/components/icons";
import { useCallback, useEffect, useState } from "react";
import { toast } from "sonner";
import { dayLabel } from "@/components/buyer/ActivityList";
import { useOpenPot, useWalletView } from "@/components/buyer/WalletNav";
import { RollingMoney } from "@/components/motion/RollingMoney";
import { PotFill } from "@/components/savings/PotCoin";
import { Button } from "@/components/ui/button";
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuTrigger } from "@/components/ui/dropdown-menu";
import { Skeleton } from "@/components/ui/skeleton";
import { MOVE_ROUND_UPS_MUTATION, POT_MOVES_QUERY, type AnswerData, type Pot, type PotMove, type PotMovesData, type PotMovesVariables, type Savings } from "@/graphql/savings";
import type { Schedule } from "@/graphql/schedules";
import type { Wallet } from "@/graphql/wallet";
import { graphql } from "@/lib/graphql";
import { formatMoney } from "@/lib/money";
import { filled, moveTitle, standing } from "@/lib/savings";
import { cn } from "@/lib/utils";
import { ClosePotDialog, MovePotDialog, PotDialog, RoundUpsDialog } from "./PotDialogs";
import { PlannedRow } from "./PlannedView";
import { DidNotLoad, Nothing, Section, ViewHeader } from "./parts";
import type { SavingsState } from "./useSavings";
import { useWalletMove } from "./useWalletMove";

type Props = {
  savings: SavingsState;
  // The wallet with only what may be set aside: not money still on its way from a bank.
  wallet: Wallet;
  onMoved: (wallet: Wallet) => void;
  onRetry: () => void;
};

export function PotsView({ savings: { savings, schedules, failed }, wallet, onMoved, onRetry }: Props) {
  const [openId, open] = useOpenPot();
  if (!savings) return failed ? <DidNotLoad what="Your pots" onRetry={onRetry} /> : <Skeleton className="h-96 rounded-[1.75rem]" />;
  const place = savings.pots.findIndex(({ id }) => id === openId);
  const pot = savings.pots[place];
  if (pot) {
    const planned = (schedules ?? []).filter(({ potId }) => potId === pot.id);
    return <OnePot key={pot.id} pot={pot} place={place} schedules={planned} savings={savings} wallet={wallet} onMoved={onMoved} onBack={() => open(null)} />;
  }
  return <AllPots savings={savings} wallet={wallet} onMoved={onMoved} onOpen={open} />;
}

function AllPots({ savings, wallet, onMoved, onOpen }: { savings: Savings; wallet: Wallet; onMoved: Props["onMoved"]; onOpen: (id: string) => void }) {
  const [adding, setAdding] = useState(false);
  const [now] = useState(() => new Date());
  const { pots, total } = savings;
  return (
    <div className="space-y-11">
      {pots.length === 0 ? (
        <>
          <ViewHeader title="Savings" note="Set aside in pots. Take it back any time." />
          <Nothing
            art="wallet"
            title="What are you saving for?"
            action={
              <Button size="lg" onClick={() => setAdding(true)} data-testid="new-pot">
                Start a pot
              </Button>
            }
          >
            A trip, a rainy day, a new bike. Money in a pot stays yours, and stays out of what you spend.
          </Nothing>
        </>
      ) : (
        <>
          <div>
            <ViewHeader
              quiet
              title="Savings"
              action={
                <Button onClick={() => setAdding(true)} data-testid="new-pot">
                  <Plus /> New pot
                </Button>
              }
            />
            <RollingMoney amount={total} testId="pots-total" className="mt-3 text-[3.5rem] leading-none font-semibold tracking-[-0.045em] md:text-[4.5rem] big-text:text-[14vw]" />
            <p className="text-muted-foreground mt-3">
              {pots.length === 1 ? "In 1 pot" : `In ${pots.length} pots`}, on top of {formatMoney(wallet.available)} ready to use
            </p>
            <ul className="mt-8 grid grid-cols-2 gap-3 lg:grid-cols-3 lg:gap-5 big-text:grid-cols-1" data-testid="pots">
              {pots.map((pot, i) => (
                <li key={pot.id} className="stagger-in @container" style={{ "--i": i } as React.CSSProperties}>
                  <button
                    type="button"
                    onClick={() => onOpen(pot.id)}
                    className="pressable focus-visible:ring-ring/50 relative flex min-h-64 w-full flex-col justify-between rounded-[1.75rem] p-4 text-left text-[#161a17] outline-none focus-visible:ring-[3px] @3xs:p-6 lg:min-h-88"
                  >
                    <PotFill pot={pot} place={i} />
                    <PotName pot={pot} />
                    <span className="relative">
                      <PotAmount amount={formatMoney(pot.balance)} />
                      <span className="mt-2 block text-sm text-pretty">{standing(pot, now)}</span>
                    </span>
                  </button>
                </li>
              ))}
              {/* One more where the last row would have a hole. */}
              <li className={cn(pots.length % 2 === 0 && "max-lg:hidden", pots.length % 3 === 0 && "lg:hidden", "big-text:hidden")}>
                <button
                  type="button"
                  onClick={() => setAdding(true)}
                  className="pressable border-foreground/25 hover:bg-accent focus-visible:ring-ring/50 flex min-h-64 w-full flex-col items-center justify-center gap-2 rounded-[1.75rem] border-[1.5px] border-dashed font-medium outline-none focus-visible:ring-[3px] lg:min-h-88"
                >
                  <Plus className="size-6" aria-hidden /> Another pot
                </button>
              </li>
            </ul>
          </div>
          <RoundUpsRow savings={savings} onMoved={onMoved} />
        </>
      )}
      {adding && (
        <PotDialog
          wallet={wallet}
          place={pots.length}
          onClose={() => setAdding(false)}
          onDone={(after, id) => {
            onMoved(after);
            if (id) onOpen(id);
          }}
        />
      )}
    </div>
  );
}

// What it is for, and how far along it is.
function PotName({ pot }: { pot: Pot }) {
  const share = filled(pot);
  return (
    <span className="relative flex items-start justify-between gap-2 text-[1.05rem] leading-snug font-semibold tracking-tight @3xs:text-xl">
      <span className="min-w-0 break-words">{pot.name}</span>
      {share !== null && <span className="tabular shrink-0">{Math.floor(share)}%</span>}
    </span>
  );
}

// As large as the tile has room for, up to 40px.
const PotAmount = ({ amount }: { amount: string }) => (
  <span className="tabular block leading-none font-semibold tracking-[-0.045em]" style={{ fontSize: `min(2.5rem, ${(150 / amount.length).toFixed(1)}cqw)` }}>
    {amount}
  </span>
);

// Round-ups for the whole wallet: what they do, what is waiting, and a way to change them.
function RoundUpsRow({ savings, onMoved }: { savings: Savings; onMoved: Props["onMoved"] }) {
  const { roundUps, pots } = savings;
  const [changing, setChanging] = useState(false);
  const into = pots.find(({ id }) => id === roundUps?.potId);
  const move = useWalletMove();

  async function moveNow() {
    if (!roundUps) return;
    const result = await move.run(`round-ups:${roundUps.waiting.amountMinor}`, async (idempotencyKey) =>
      (await graphql<AnswerData, { input: { idempotencyKey: string } }>(MOVE_ROUND_UPS_MUTATION, { input: { idempotencyKey } })).answer,
    );
    if (!result?.wallet) return;
    onMoved(result.wallet);
    toast.success("Your round-ups are in the pot");
  }

  return (
    <Section title="Round-ups">
      <div className="surface max-w-2xl divide-y">
        <div>
          <button
            type="button"
            onClick={() => setChanging(true)}
            data-testid="round-ups"
            className="pressable focus-visible:ring-ring/50 flex w-full items-center gap-3.5 rounded-xl py-4 text-left text-[0.95rem] outline-none focus-visible:ring-[3px]"
          >
            <CircleDollarSign className="size-5 shrink-0" aria-hidden />
            <span className="min-w-0 flex-1">
              <span className="block font-medium">{into ? `Your change goes to ${into.name}` : "Save your change"}</span>
              <span className="text-muted-foreground block text-pretty">
                {roundUps ? `${roundUps.multiple === 1 ? "The change" : `${roundUps.multiple} times the change`} to the next dollar, once a day.` : "Pay $4.60, and $0.40 goes to a pot."}
              </span>
            </span>
            <ChevronRight className="text-muted-foreground size-5 shrink-0" aria-hidden />
          </button>
        </div>
        {roundUps && roundUps.waiting.amountMinor !== "0" && (
          <div className="flex items-center justify-between gap-4 py-3 text-sm big-text:flex-wrap">
            <span>
              <span className="tabular font-medium">{formatMoney(roundUps.waiting)}</span>{" "}
              <span className="text-muted-foreground">
                waiting from {roundUps.purchases} {roundUps.purchases === 1 ? "purchase" : "purchases"}
              </span>
            </span>
            <Button variant="outline" size="sm" disabled={move.busy} onClick={() => void moveNow()}>
              {move.busy && <Loader2 className="animate-spin" />} Move now
            </Button>
          </div>
        )}
      </div>
      {move.error && (
        <p role="alert" className="text-destructive text-sm">
          {move.error}
        </p>
      )}
      {changing && <RoundUpsDialog savings={savings} onClose={() => setChanging(false)} onDone={onMoved} />}
    </Section>
  );
}

function OnePot({
  pot,
  place,
  schedules,
  savings,
  wallet,
  onMoved,
  onBack,
}: {
  pot: Pot;
  place: number;
  schedules: Schedule[];
  savings: Savings;
  wallet: Wallet;
  onMoved: Props["onMoved"];
  onBack: () => void;
}) {
  const [sheet, setSheet] = useState<"in" | "out" | "edit" | "close" | null>(null);
  const [now] = useState(() => new Date());
  const [, go] = useWalletView();
  const close = () => setSheet(null);
  return (
    <div className="lg:grid lg:grid-cols-[minmax(0,1fr)_minmax(0,1.1fr)] lg:gap-x-18">
      <div className="lg:sticky lg:top-24 lg:self-start">
        <div className="flex items-center justify-between">
          <Button variant="ghost" size="sm" className="-ml-3" onClick={onBack}>
            <ArrowLeft /> All pots
          </Button>
          <DropdownMenu>
            <DropdownMenuTrigger asChild>
              <Button variant="ghost" size="icon" aria-label={`More for ${pot.name}`}>
                <MoreHorizontal />
              </Button>
            </DropdownMenuTrigger>
            <DropdownMenuContent align="end">
              <DropdownMenuItem onSelect={() => setSheet("edit")}>Change name or goal</DropdownMenuItem>
              <DropdownMenuItem onSelect={() => setSheet("close")}>Close this pot</DropdownMenuItem>
            </DropdownMenuContent>
          </DropdownMenu>
        </div>
        <section aria-label={pot.name} className="@container mt-3">
          <div className="relative flex min-h-96 flex-col justify-between rounded-[1.75rem] p-6 text-[#161a17] @sm:p-8 lg:min-h-120">
            <PotFill pot={pot} place={place} />
            <div className="relative flex items-start justify-between gap-4">
              <h1 className="font-display min-w-0 text-[2rem] leading-[1.06] break-words">{pot.name}</h1>
              {pot.goal && <p className="tabular font-display text-[2rem] leading-[1.06]">{Math.floor(filled(pot) ?? 0)}%</p>}
            </div>
            <div className="relative">
              <p className="leading-none font-semibold tracking-[-0.045em]" style={{ fontSize: `min(4.5rem, ${(138 / formatMoney(pot.balance).length).toFixed(1)}cqw)` }}>
                <RollingMoney amount={pot.balance} testId="pot-balance" />
              </p>
              <p className="mt-4 max-w-xs text-pretty">
                {pot.goal && `Of ${formatMoney(pot.goal)}. `}
                {standing(pot, now)}
              </p>
            </div>
          </div>
        </section>
        <div className="mt-4 grid grid-cols-2 gap-3 big-text:grid-cols-1">
          <Button size="xl" onClick={() => setSheet("in")}>
            Put in
          </Button>
          <Button size="xl" variant="outline" disabled={pot.balance.amountMinor === "0"} onClick={() => setSheet("out")}>
            Take out
          </Button>
        </div>
      </div>
      <div className="mt-11 space-y-11 lg:mt-12">
        {schedules.length > 0 && (
          <Section title="Planned">
            <ul className="divide-y border-t">
              {schedules.map((schedule) => (
                <li key={schedule.id}>
                  <PlannedRow schedule={schedule} onOpen={() => go("planned")} />
                </li>
              ))}
            </ul>
          </Section>
        )}
        <Moves pot={pot} roundUps={savings.roundUps?.potId === pot.id} />
      </div>
      {(sheet === "in" || sheet === "out") && <MovePotDialog pot={pot} wallet={wallet} out={sheet === "out"} onClose={close} onDone={onMoved} />}
      {sheet === "edit" && <PotDialog pot={pot} place={place} wallet={wallet} onClose={close} onDone={onMoved} />}
      {sheet === "close" && (
        <ClosePotDialog
          pot={pot}
          onClose={close}
          onDone={(after) => {
            onBack();
            onMoved(after);
          }}
        />
      )}
    </div>
  );
}

const PAGE = 20;

// What went in and out. Read again whenever the pot's balance changes.
function Moves({ pot, roundUps }: { pot: Pot; roundUps: boolean }) {
  const [page, setPage] = useState<{ entries: PotMove[]; nextCursor: string | null } | null>(null);
  const [failed, setFailed] = useState(false);
  const [more, setMore] = useState(false);
  const { id } = pot;

  const read = useCallback(
    async (after: string | null, signal?: AbortSignal) => {
      const { viewer } = await graphql<PotMovesData, PotMovesVariables>(POT_MOVES_QUERY, { id, first: PAGE, after }, { signal });
      return viewer?.wallet.pot?.moves ?? { entries: [], nextCursor: null };
    },
    [id],
  );

  useEffect(() => {
    const controller = new AbortController();
    read(null, controller.signal)
      .then((first) => {
        setPage(first);
        setFailed(false);
      })
      .catch(() => !controller.signal.aborted && setFailed(true));
    return () => controller.abort();
  }, [read, pot.balance.amountMinor]);

  async function older() {
    if (!page?.nextCursor) return;
    setMore(true);
    try {
      const next = await read(page.nextCursor);
      setPage({ entries: [...page.entries, ...next.entries], nextCursor: next.nextCursor });
    } catch {
      toast.error("Could not load more. Try again.");
    } finally {
      setMore(false);
    }
  }

  if (!page) return failed ? <p className="text-muted-foreground">What went in and out did not load. Refresh to try again.</p> : <Skeleton className="h-48 rounded-[1.25rem]" />;
  if (page.entries.length === 0) {
    return <p className="text-muted-foreground text-pretty">{roundUps ? "The change from your next purchase lands here." : "Nothing in here yet. Any amount is a start."}</p>;
  }
  return (
    <Section title="In and out">
      <ul className="surface divide-y" data-testid="pot-moves">
        {page.entries.map((move) => {
          const out = move.amount.amountMinor.startsWith("-");
          return (
            <li key={move.id} className="flex items-center justify-between gap-4 py-3.5">
              <span className="min-w-0">
                <span className="block text-[0.95rem] font-medium">{moveTitle(move)}</span>
                <span className="text-muted-foreground block text-sm">{dayLabel(new Date(move.createdAt))}</span>
              </span>
              <span className="tabular shrink-0 font-semibold">
                {out ? "−" : "+"}
                {formatMoney({ ...move.amount, amountMinor: move.amount.amountMinor.replace("-", "") })}
              </span>
            </li>
          );
        })}
      </ul>
      {page.nextCursor && (
        <Button variant="outline" className="w-full" disabled={more} onClick={() => void older()}>
          {more && <Loader2 className="animate-spin" />} Show older
        </Button>
      )}
    </Section>
  );
}
