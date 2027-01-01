import { Coin } from "@/components/brand/Coin";
import { usd } from "@/components/demo/LiveFeed";
import { Check, X } from "@/components/icons";
import { Face } from "@/components/map/Tile";
import type { Chase } from "@/lib/demo/chase";
import { cn } from "@/lib/utils";

// Five people, one below the other, and the money on its way down. Beside each transfer is what core made of it by itself; on the
// right Flink, joined to every transfer it has seen, and once it knows, to the one that is stopped.
export function Chain({ plan, chase, running }: { /** Who they are and how much moves, also before anything has. */ plan: Chase; chase: Chase | null; running: boolean }) {
  const { names, amounts, stops_at } = plan;
  const hops = chase?.hops ?? [];
  const found = chase?.found ?? null;
  const last = amounts.length - 1;
  /** The middle of a transfer, in per cent of the height between the first person and the last. */
  const middle = (i: number) => ((i + 0.5) / amounts.length) * 100;
  const eye = middle(1);
  return (
    <div className="relative mx-auto w-full max-w-[38rem] pb-7 [--step:6.1rem] sideways:pb-5 sideways:[--step:4.7rem] lg:[--step:8.1rem]">
      <div className="relative mt-7" style={{ height: `calc(var(--step) * ${amounts.length})` }}>
        <svg viewBox="0 0 100 100" preserveAspectRatio="none" aria-hidden fill="none" stroke={found ? "var(--gold)" : "white"} className="absolute inset-y-0 right-18 h-full w-[15%] lg:right-26 lg:w-[31%]">
          {amounts.map((_, i) => {
            const [from, to] = i === last ? [eye + 9, middle(i)] : [eye + (i - 1) * 3, middle(i)];
            const lit = i === last ? found !== null : hops[i] !== undefined;
            return <path key={i} d={`M100 ${from}C45 ${from} 55 ${to} 0 ${to}`} vectorEffect="non-scaling-stroke" strokeWidth={found ? 2 : 1.5} strokeOpacity={lit ? (found ? 0.95 : 0.55) : i === last ? 0 : 0.14} strokeDasharray={i === last ? "5 5" : undefined} className="transition-[stroke-opacity] duration-500" />;
          })}
        </svg>
        <div className="absolute right-0 w-18 -translate-y-1/2 text-center lg:w-26" style={{ top: `${eye}%` }}>
          <div className={cn("mx-auto grid size-15 place-items-center rounded-[28%] border transition-colors duration-500 lg:size-20", found ? "border-gold bg-gold text-gold-foreground" : "border-white/16 bg-[#2a3b5b] text-white")}>
            <Face id="flink" className="size-[56%]" />
          </div>
          <p className="absolute inset-x-0 top-full mt-2 text-sm leading-tight font-medium lg:text-base">Flink</p>
        </div>
        <ol>
          {names.map((name, i) => {
            const holds = i === 0 ? hops.length === 0 : hops[i - 1]?.went && !hops[i]?.went;
            return (
              <li key={name} className="absolute left-0 flex h-14 -translate-y-1/2 items-center gap-3" style={{ top: `${(i / last) * (last / amounts.length) * 100}%` }}>
                <Coin name={name} className={cn("z-1 size-11 text-lg transition-[filter,opacity] duration-500 lg:size-14 lg:text-2xl", !holds && "opacity-45")} />
                <span className={cn("transition-colors duration-500 lg:text-lg", holds ? "font-medium" : "text-vault-muted")}>{name}</span>
              </li>
            );
          })}
        </ol>
        <ol>
          {amounts.map((amount, i) => (
            <Transfer key={i} amount={amount} hop={hops[i]} stopsAt={stops_at} top={(i / amounts.length) * 100} next={running && i === hops.length && (i < last || found !== null)} />
          ))}
        </ol>
      </div>
      {found && (
        <p className="view-in absolute right-0 hidden text-right leading-snug lg:block" style={{ top: `calc(1.75rem + var(--step) * 2.4)` }}>
          Same money,
          <br />
          three times
        </p>
      )}
    </div>
  );
}

function Transfer({ amount, hop, stopsAt, top, next }: { amount: number; hop?: Chase["hops"][number]; stopsAt: number; top: number; next: boolean }) {
  const stopped = hop?.went === false;
  return (
    <li className="absolute left-0 h-[var(--step)] w-[62%] lg:w-[58%]" style={{ top: `${top}%` }}>
      <span aria-hidden className="absolute inset-y-5.5 left-5.5 w-0.5 -translate-x-1/2 overflow-hidden rounded-full bg-white/14 lg:inset-y-7 lg:left-7">
        <span className={cn("absolute inset-x-0 top-0 bg-gold transition-[height] duration-500 ease-out", hop ? (stopped ? "h-1/2" : "h-full") : "h-0")} />
      </span>
      {hop && (
        <span aria-hidden className={cn("view-in absolute top-1/2 left-5.5 z-1 grid size-5 -translate-1/2 place-items-center rounded-full lg:left-7 lg:size-6", stopped ? "bg-gold text-gold-foreground" : "border border-white/40 bg-(--vault) text-white")}>
          {stopped ? <X className="size-3.5" /> : <Check className="size-3.5" />}
        </span>
      )}
      <div className={cn("absolute top-1/2 left-14 -translate-y-1/2 transition-colors duration-500 lg:left-17", !hop && !next && "text-[#8fa3c4]")}>
        <p className="font-display tabular text-[1.35rem] leading-none lg:text-[1.75rem]">{usd(amount)}</p>
        <p className="text-vault-muted mt-1 text-sm leading-tight whitespace-nowrap lg:mt-1.5">
          {!hop && (next ? "Checking" : "\u00a0")}
          {hop && (stopped ? `${hop.points} points, stopped` : `${hop.points} of ${stopsAt} points`)}
          {hop?.went && <span className="max-[23rem]:sr-only">, let through</span>}
        </p>
      </div>
    </li>
  );
}
