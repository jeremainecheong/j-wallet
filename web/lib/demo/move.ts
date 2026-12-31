// A recorded run of `make move-drill`: a shop moves to another database and back while customers pay it. This works out
// what to show at any moment of it. Times are milliseconds since the first customer.

export type Side = "home" | "second";
export type Switch = { to: Side; closed: number; for: number; steps: Record<"close" | "drain" | "check" | "open", number> };
export type Recording = {
  recorded: string;
  lasts: number;
  requests: number;
  failed: number;
  copy: { from: number; to: number; rows: number; compared: number };
  switches: Switch[];
  /** [asked for, how long the answer took, 1 at the shop that moves and 0 next door] */
  payments: [number, number, number][];
};

export type Payment = { asked: number; told: number; busy: boolean; /** Where the money was written down. */ side: Side };

// Most of it is played faster than it was, and the parts of a second that matter much slower.
const FAST = 2.5;
const SLOW = 0.2;
const AROUND = { before: 150, after: 500 };

/** One stretch of the film: from and to on the clock of the run, starts on the clock of the film. */
export type Stretch = { from: number; to: number; starts: number; speed: number };

export function stretches({ switches, lasts }: { switches: Pick<Switch, "closed" | "for">[]; lasts: number }, [fast, slow] = [FAST, SLOW]): Stretch[] {
  const parts: Stretch[] = [];
  let [from, starts] = [0, 0];
  const play = (to: number, speed: number) => {
    if (to <= from) return;
    parts.push({ from, to, starts, speed });
    starts += (to - from) / speed;
    from = to;
  };
  for (const { closed, for: ms } of switches) {
    play(closed - AROUND.before, fast);
    play(closed + ms + AROUND.after, slow);
  }
  play(lasts, fast);
  return parts;
}

const last = <T,>(list: T[], fits: (one: T) => boolean) => list.findLast(fits) ?? list[0];

/** When in the film something is shown that happened at a moment of the run, and the other way round. */
export const shownAt = (parts: Stretch[], ms: number) => {
  const part = last(parts, ({ from }) => from <= ms);
  return part.starts + (ms - part.from) / part.speed;
};
export const ranAt = (parts: Stretch[], shown: number) => {
  const part = last(parts, ({ starts }) => starts <= shown);
  return Math.min(part.from + (shown - part.starts) * part.speed, part.to);
};
export const speedAt = (parts: Stretch[], shown: number) => last(parts, ({ starts }) => starts <= shown).speed;
export const filmLength = (parts: Stretch[]) => shownAt(parts, parts.at(-1)!.to);

/** Which database may take the shop's money, or null while it is between them. */
export function openOn(switches: Switch[], ms: number): Side | null {
  let side: Side = "home";
  for (const { to, closed, for: during } of switches) {
    if (ms < closed) break;
    if (ms < closed + during) return null;
    side = to;
  }
  return side;
}

export const payments = ({ payments: rows, switches }: Recording): Payment[] =>
  rows.map(([asked, took, busy]) => {
    const told = asked + took;
    // An answer never comes while the shop is closed, except one that was decided just before.
    const side = busy ? (openOn(switches, told) ?? openOn(switches, asked) ?? "home") : "home";
    return { asked, told, busy: busy === 1, side };
  });

export type Phase = "selling" | "copying" | "following" | "closed" | "away" | "back";

export function phaseAt({ copy, switches }: Recording, ms: number): Phase {
  const side = openOn(switches, ms);
  if (side === null) return "closed";
  if (side === "second") return "away";
  if (switches.length > 0 && ms >= switches[0].closed) return "back";
  if (ms >= copy.to) return "following";
  return ms >= copy.from ? "copying" : "selling";
}

/** What has come of it by then: how many have paid, and how many are waiting for their answer. */
export function soFar(all: Payment[], ms: number): { paid: number; waiting: number } {
  let [paid, waiting] = [0, 0];
  for (const { asked, told, busy } of all) {
    if (told <= ms) paid++;
    else if (asked <= ms && busy) waiting++;
  }
  return { paid, waiting };
}

/** The payments that met a closed door. */
export const caught = (all: Payment[], switches: Switch[]) =>
  all.filter(({ asked, told, busy }) => busy && switches.some(({ closed, for: ms }) => asked < closed + ms && told > closed + ms));

export function median(values: number[]): number {
  const sorted = values.toSorted((a, b) => a - b);
  return sorted[Math.ceil(sorted.length / 2) - 1] ?? 0;
}
