// A burst of payments as ruby/demo's Burst reports it, and what the page works out from it.

export const TROUBLES = ["none", "lost", "rush", "broke"] as const;
export type Trouble = (typeof TROUBLES)[number];

export type Answer = { number: number; from: number; to: number; amount: number; at: number; took: number; copies: number; result: "paid" | "declined" | "failed" };
/** at: ms into the burst. others: ms somebody else's wallet took to read. */
export type Sample = { at: number; balances: number[]; limit: number; others: number };
export type Check = { name: "total" | "recount" | "once" | "balanced" | "floor"; ok: boolean; found: number; expected: number; looked_at: number; sql: string };

export type Figures = {
  sent: number;
  paid: number;
  declined: number;
  failed: number;
  moved: number;
  repeats: number;
  mixed_up: number;
  run_again: number;
  slowed: number;
  per_second: number;
  median: number | null;
  p95: number | null;
  p99: number | null;
  slowest: number | null;
};

type Facts = {
  id: string;
  size: number;
  trouble: Trouble;
  state: "running" | "checking" | "done" | "failed";
  fired_by: "visitor" | "server";
  fired_at: number;
  elapsed: number;
  most_at_once: number;
  usual: number | null;
  bearable: number | null;
  figures: Figures;
  proof: Check[] | null;
  line: string | null;
};
export type Burst = Facts & { answers: Answer[]; samples: Sample[] };

// Lists travel as plain rows, several times a second.
export type BurstWire = Facts & { answers: (number | string)[][]; samples: [number, number[], number, number][] };
export type Hall = { ready: boolean; people: string[]; opening: number; total: number; sizes: number[]; so_far: { bursts: number; payments: number; right: number } };
export type HallWire = Hall & { burst: BurstWire | null };

/** What is known after another look: what was seen before, and what is new. */
export function add(seen: Burst | null, wire: BurstWire): Burst {
  const before = seen?.id === wire.id ? seen : null;
  const answers = wire.answers.map(([number, from, to, amount, at, took, copies, result]) => ({ number, from, to, amount, at, took, copies, result }) as Answer);
  const samples = wire.samples.map(([at, balances, limit, others]) => ({ at, balances, limit, others }));
  return { ...wire, answers: [...(before?.answers ?? []), ...answers], samples: [...(before?.samples ?? []), ...samples] };
}

export const over = (burst: Burst) => burst.state === "done" || burst.state === "failed";
export const right = (burst: Burst) => burst.state === "done" && burst.figures.mixed_up === 0 && burst.figures.failed === 0 && (burst.proof ?? []).every((check) => check.ok);

/** Payments a second in each stretch of `width` ms. The last stretch is left out while it is still filling. */
export function paces(answers: Answer[], elapsed: number, width = 250): number[] {
  const bins = new Array<number>(Math.max(0, Math.ceil(elapsed / width))).fill(0);
  for (const { at, result } of answers) if (result === "paid" && at < bins.length * width) bins[Math.floor(at / width)] += 1;
  const part = elapsed % width;
  // A short last stretch would look like a sudden stop.
  if (part > 0 && part < width / 2) bins.pop();
  return bins.map((count) => (count * 1000) / width);
}

export type Point = { x: number; y: number };

/** Where person i of n stands on the ring, the first at the top. */
export const seat = (i: number, n: number, radius: number): Point => {
  const angle = (i / n) * Math.PI * 2 - Math.PI / 2;
  return { x: Math.cos(angle) * radius, y: Math.sin(angle) * radius };
};

/**
 * The control point of a payment's curve. It bends round the middle, where the total stands, so that all the curves
 * together leave a clear circle there, like the engraving on a banknote. Payments the other way bend the other way.
 */
export function bend(from: number, to: number, n: number, radius: number, sway = 0): Point {
  const a = seat(from, n, radius);
  const b = seat(to, n, radius);
  const middle = { x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 };
  const far = Math.hypot(middle.x, middle.y);
  // Straight across, either side will do: the direction decides.
  const out = far > radius * 0.01 ? { x: middle.x / far, y: middle.y / far } : { x: (b.y - a.y) / (2 * radius), y: (a.x - b.x) / (2 * radius) };
  const reach = radius * 0.46 + far * 0.36 + sway * radius;
  const push = 2 * (reach - far);
  return { x: middle.x + out.x * push, y: middle.y + out.y * push };
}

/** A point on a quadratic curve. */
export const along = (a: Point, c: Point, b: Point, t: number): Point => ({
  x: (1 - t) ** 2 * a.x + 2 * (1 - t) * t * c.x + t * t * b.x,
  y: (1 - t) ** 2 * a.y + 2 * (1 - t) * t * c.y + t * t * b.y,
});
