// Two recorded runs of test/cells/run.sh: in one a cell breaks three times, in the other one gets too busy. This works out
// what to show at any moment. Times are milliseconds since the first customer. The first cell is always the one in trouble.
import { stretches, type Stretch } from "./move";

export type Run = {
  recorded: string;
  /** How many things were wrong in the books afterwards. */
  wrong: number;
  mode: "break" | "busy";
  cells: string[];
  shops: { cell: string }[];
  phases: { name: string; from: number; to: number }[];
  /** [wanted to pay, shop, cell of their wallet, how long until they knew, 1 when the first try got no answer] */
  visits: number[][];
  /** at is in seconds, and each cell's figure is a part of 1. */
  load?: ({ at: number } & Record<string, number | null>)[];
  /** at is when it was open again. */
  moves?: { at: number; shop: number; to: string; closed: number }[];
};
export type Visit = { asked: number; told: number; shop: number; /** Where the shop was by then, and where the wallet is. */ cell: number; wallet: number; again: boolean };
/** What somebody needs from the cell in trouble. */
export type Needs = "shop" | "wallet" | "nothing";

const lasts = ({ phases }: Run) => phases.at(-1)!.to;
export const starts = ({ phases }: Run) => phases[0].from;

export const film = (run: Run): Stretch[] =>
  stretches({ switches: (run.moves ?? []).map(({ at, closed }) => ({ closed: at - closed, for: closed })), lasts: lasts(run) }, run.mode === "busy" ? [4, 0.4] : [2.5, 1]);

/** The cell a shop is in. While it moves it still counts for the old one. */
export function cellOf({ shops, cells, moves = [] }: Run, shop: number, ms: number): number {
  const moved = moves.findLast((move) => move.shop === shop && move.at <= ms);
  return cells.indexOf(moved?.to ?? shops[shop].cell);
}

export const visits = (run: Run): Visit[] =>
  run.visits.map(([asked, shop, wallet, took, again]) => ({ asked, told: asked + took, shop, cell: cellOf(run, shop, asked + took), wallet, again: again === 1 }));

export function needs({ shops, cells }: Run, { shop, wallet }: Pick<Visit, "shop" | "wallet">): Needs {
  if (shops[shop].cell === cells[0]) return "shop";
  return wallet === 0 ? "wallet" : "nothing";
}

export const phaseAt = ({ phases }: Run, ms: number) => (phases.findLast(({ from }) => from <= ms) ?? phases[0]).name;

const BROKEN = ["killed", "frozen", "database frozen"];
export const isBroken = (run: Run, ms: number) => BROKEN.includes(phaseAt(run, ms));
export const breaks = ({ phases }: Run) => phases.filter(({ name }) => BROKEN.includes(name));

/** How busy a cell's database was, by the last figure it gave. */
export const loadAt = ({ load = [], cells }: Run, cell: number, ms: number) => load.findLast(({ at }) => at * 1000 <= ms)?.[cells[cell]] ?? 0;

export function soFar(all: Visit[], ms: number): { paid: number; waiting: number } {
  let [paid, waiting] = [0, 0];
  for (const { asked, told } of all) {
    if (told <= ms) paid++;
    else if (asked <= ms) waiting++;
  }
  return { paid, waiting };
}

/** Everybody who came during the run's phases. What came before them was only to warm up. */
export const measured = (run: Run) => visits(run).filter(({ asked }) => asked >= starts(run) && asked < lasts(run));

/** How busy the first cell was at its worst, and on average once the last shop had left and a new figure was in. */
export function relief(run: Run): { worst: number; after: number } {
  const SETTLED = 10; // seconds: a figure is an average of that many
  const left = Math.max(...(run.moves ?? []).map(({ at }) => at)) / 1000;
  const of = (rows: NonNullable<Run["load"]>) => rows.map((row) => row[run.cells[0]] ?? 0);
  const [before, after] = [of(run.load!.filter(({ at }) => at <= left + SETTLED)), of(run.load!.filter(({ at }) => at > left + SETTLED))];
  return { worst: Math.max(...before), after: after.reduce((sum, one) => sum + one, 0) / after.length };
}
