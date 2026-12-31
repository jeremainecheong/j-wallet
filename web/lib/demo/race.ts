// Two ledgers writing down the same number of payments, as a test machine recorded it.

/** How many were safely written down after each step of so many milliseconds. */
export type Lane = { every: number; counts: number[] };
export type Race = { recorded: string; payments: number; database: Lane; engine: Lane };

/** Milliseconds until all of them were written down. */
export const finish = ({ every, counts }: Lane, payments: number) => (counts.findIndex((count) => count >= payments) + 1) * every;

/** How many were written down by then. */
export function writtenBy({ every, counts }: Lane, ms: number, payments: number): number {
  const step = Math.floor(ms / every) - 1;
  return step < 0 ? 0 : Math.min(payments, counts[Math.min(step, counts.length - 1)]);
}
