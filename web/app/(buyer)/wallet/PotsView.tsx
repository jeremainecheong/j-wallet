"use client";

// Savings pots: all of them, or the one in ?pot=.
import { ArtIcon } from "@/components/art-icons";
import { ArrowLeft, ChevronRight, CircleDollarSign, Loader2, MoreHorizontal, Plus, RefreshCw } from "@/components/icons";
import { useCallback, useEffect, useState } from "react";
import { toast } from "sonner";
import { dayLabel } from "@/components/buyer/ActivityList";
import { useOpenPot, useWalletView } from "@/components/buyer/WalletNav";
import { RollingMoney } from "@/components/motion/RollingMoney";
import { PotCoin } from "@/components/savings/PotCoin";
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
import { Section, ViewHeader } from "./parts";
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
  if (!savings) {
    if (!failed) return <Skeleton className="h-96 rounded-3xl" />;
    return (
      <div className="surface flex flex-col items-center gap-4 px-6 py-10 text-center" role="alert">
        <p className="text-muted-foreground text-sm">Your pots did not load.</p>
        <Button variant="outline" onClick={onRetry}>
          <RefreshCw /> Try again
        </Button>
      </div>
    );
  }
  const pot = savings.pots.find(({ id }) => id === openId);
  if (pot) return <OnePot key={pot.id} pot={pot} schedules={(schedules ?? []).filter(({ potId }) => potId === pot.id)} savings={savings} wallet={wallet} onMoved={onMoved} onBack={() => open(null)} />;
  return <AllPots savings={savings} wallet={wallet} onMoved={onMoved} onOpen={open} />;
}

function AllPots({ savings, wallet, onMoved, onOpen }: { savings: Savings; wallet: Wallet; onMoved: Props["onMoved"]; onOpen: (id: string) => void }) {
  const [adding, setAdding] = useState(false);
  const [now] = useState(() => new Date());
  const { pots, total } = savings;
  return (
    <div className="space-y-7">
      <div className="flex items-end justify-between gap-4 pr-1 big-text:flex-wrap">
        <ViewHeader title="Savings" note="Set aside in pots. Take it back any time." />
        {pots.length > 0 && (
          <Button onClick={() => setAdding(true)} data-testid="new-pot">
            <Plus /> New pot
          </Button>
        )}
      </div>
      {pots.length === 0 ? (
        <div className="surface flex flex-col items-center px-6 py-8 text-center">
          <ArtIcon name="coin" className="mb-3 size-28" />
          <p className="font-medium">What are you saving for?</p>
          <p className="text-muted-foreground mt-1 max-w-xs text-sm text-pretty">
            A trip, a rainy day, a new bike. Money in a pot stays yours, and stays out of what you spend.
          </p>
          <Button className="mt-5" onClick={() => setAdding(true)} data-testid="new-pot">
            Start a pot
          </Button>
        </div>
      ) : (
        <>
          <div className="px-4">
            <RollingMoney amount={total} testId="pots-total" className="text-[2.6rem] leading-none font-semibold tracking-tight" />
            <p className="text-muted-foreground mt-2 text-sm">
              {pots.length === 1 ? "In 1 pot" : `In ${pots.length} pots`}, on top of {formatMoney(wallet.available)} ready to use
            </p>
          </div>
          <ul className="grid grid-cols-1 gap-3" data-testid="pots">
            {pots.map((pot, i) => (
              <li key={pot.id} className="stagger-in" style={{ "--i": i } as React.CSSProperties}>
                <PotRow pot={pot} now={now} onOpen={() => onOpen(pot.id)} />
              </li>
            ))}
          </ul>
          <RoundUpsRow savings={savings} onMoved={onMoved} />
        </>
      )}
      {adding && (
        <PotDialog
          wallet={wallet}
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

function PotRow({ pot, now, onOpen }: { pot: Pot; now: Date; onOpen: () => void }) {
  return (
    <button
      type="button"
      onClick={onOpen}
      className="surface pressable hover:bg-accent/40 focus-visible:ring-ring/50 flex w-full items-center gap-4 p-4 text-left outline-none focus-visible:ring-[3px]"
    >
      <PotCoin pot={pot} className="size-14 text-2xl" />
      <span className="min-w-0 flex-1">
        <span className="flex items-baseline justify-between gap-3 big-text:flex-col">
          <span className="min-w-0 truncate font-medium">{pot.name}</span>
          <span className="tabular shrink-0 font-semibold">{formatMoney(pot.balance)}</span>
        </span>
        <span className="text-muted-foreground mt-0.5 block text-sm text-pretty">{standing(pot, now)}</span>
      </span>
    </button>
  );
}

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
      <div className="surface divide-y px-4">
        <div>
          <button
            type="button"
            onClick={() => setChanging(true)}
            data-testid="round-ups"
            className="pressable focus-visible:ring-ring/50 flex w-full items-center gap-3 rounded-xl py-4 text-left text-sm outline-none focus-visible:ring-[3px]"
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
        <p role="alert" className="text-destructive px-4 text-sm">
          {move.error}
        </p>
      )}
      {changing && <RoundUpsDialog savings={savings} onClose={() => setChanging(false)} onDone={onMoved} />}
    </Section>
  );
}

function OnePot({ pot, schedules, savings, wallet, onMoved, onBack }: { pot: Pot; schedules: Schedule[]; savings: Savings; wallet: Wallet; onMoved: Props["onMoved"]; onBack: () => void }) {
  const [sheet, setSheet] = useState<"in" | "out" | "edit" | "close" | null>(null);
  const [now] = useState(() => new Date());
  const share = filled(pot);
  const [, go] = useWalletView();
  const close = () => setSheet(null);
  return (
    <div className="space-y-7">
      <div className="flex items-center justify-between">
        <Button variant="ghost" size="sm" onClick={onBack}>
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
      <section className="flex flex-col items-center text-center" aria-label={pot.name}>
        <PotCoin pot={pot} className="size-36 text-6xl" />
        <h1 className="font-display mt-5 max-w-full text-2xl break-words">{pot.name}</h1>
        <RollingMoney amount={pot.balance} testId="pot-balance" className="mt-2 text-[3rem] leading-none font-semibold tracking-tight big-text:text-[12vw]" />
        <p className="text-muted-foreground mt-3 max-w-xs text-sm text-pretty">
          {pot.goal && `${Math.floor(share ?? 0)}% of ${formatMoney(pot.goal)}. `}
          {pot.goal && standing(pot, now)}
        </p>
        <div className="mt-6 grid w-full grid-cols-2 gap-3 big-text:grid-cols-1">
          <Button size="lg" onClick={() => setSheet("in")}>
            Put in
          </Button>
          <Button size="lg" variant="outline" disabled={pot.balance.amountMinor === "0"} onClick={() => setSheet("out")}>
            Take out
          </Button>
        </div>
      </section>
      {schedules.length > 0 && (
        <Section title="Planned">
          <ul className="grid grid-cols-1 gap-3">
            {schedules.map((schedule) => (
              <li key={schedule.id}>
                <PlannedRow schedule={schedule} onOpen={() => go("planned")} />
              </li>
            ))}
          </ul>
        </Section>
      )}
      <Moves pot={pot} roundUps={savings.roundUps?.potId === pot.id} />
      {(sheet === "in" || sheet === "out") && <MovePotDialog pot={pot} wallet={wallet} out={sheet === "out"} onClose={close} onDone={onMoved} />}
      {sheet === "edit" && <PotDialog pot={pot} wallet={wallet} onClose={close} onDone={onMoved} />}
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

  if (!page) return failed ? <p className="text-muted-foreground px-4 text-sm">What went in and out did not load. Refresh to try again.</p> : <Skeleton className="h-48 rounded-3xl" />;
  if (page.entries.length === 0) {
    return <p className="text-muted-foreground px-4 text-center text-sm text-pretty">{roundUps ? "The change from your next purchase lands here." : "Nothing in here yet. Any amount is a start."}</p>;
  }
  return (
    <Section title="In and out">
      <ul className="surface divide-y px-4" data-testid="pot-moves">
        {page.entries.map((move) => {
          const out = move.amount.amountMinor.startsWith("-");
          return (
            <li key={move.id} className="flex items-center justify-between gap-4 py-3.5 text-sm">
              <span className="min-w-0">
                <span className="block font-medium">{moveTitle(move)}</span>
                <span className="text-muted-foreground block">{dayLabel(new Date(move.createdAt))}</span>
              </span>
              <span className={cn("tabular shrink-0 font-semibold", !out && "text-success")}>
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
