// Stolen money passed from account to account, as ruby/demo's Chase reports it: what core made of every transfer by itself, and
// when Flink, which sees them all, noticed.

/** One transfer. Times are milliseconds since the start. */
export type Hop = { at: number; took: number; /** What core's own check gave it. */ points: number; went: boolean };
export type Chase = {
  id: string;
  /** Unix seconds. */
  at: number;
  over: boolean;
  names: string[];
  amounts: number[];
  /** From this many points on a transfer waits for a person. */
  stops_at: number;
  hops: Hop[];
  /** after: since the third transfer had gone through. */
  found: { at: number; after: number } | null;
};

/** As much of a finished chase as had happened by then. */
export function upTo(chase: Chase, ms: number): Chase {
  const hops = chase.hops.filter(({ at, took }) => at + took <= ms);
  return { ...chase, hops, found: chase.found && chase.found.at <= ms ? chase.found : null, over: chase.over && hops.length === chase.hops.length };
}

export const caught = ({ found, hops }: Chase) => found !== null && hops.some(({ went }) => !went);

export const seconds = (ms: number) => `${(ms / 1000).toFixed(1)} s`;
