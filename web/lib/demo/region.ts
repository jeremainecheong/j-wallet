// A region lost while customers pay, as test/regions/run.sh recorded it. The regions were simulated on one machine.

export type RegionId = "singapore" | "kuala-lumpur" | "jakarta";
/** Asked, confirmed (both in ms from when the region was lost), and which region confirmed it. */
export type Answer = [asked: number, confirmed: number, by: number];
export type Loss = {
  /** Seconds, as the drill worked them out over the whole run. */
  silence: number;
  longest: number;
  asked: number;
  confirmed: number;
  /** The part that is played back, in the order in which they asked. */
  answers: Answer[];
};
export type Recording = { recorded: string; losses: Record<RegionId, Loss> };

/** In the order the drill numbers them. */
export const REGIONS: { id: RegionId; name: string; role: string; north: number; east: number }[] = [
  { id: "singapore", name: "Singapore", role: "Leads", north: 1.35, east: 103.85 },
  { id: "kuala-lumpur", name: "Kuala Lumpur", role: "Next in line", north: 3.14, east: 101.69 },
  { id: "jakarta", name: "Jakarta", role: "Deciding vote", north: -6.2, east: 106.85 },
];

/** Milliseconds shown before the region is lost. */
export const BEFORE = 3_000;

/** When there is nothing more to see: everybody who had to wait has an answer. */
export const ending = ({ silence, answers }: Loss) => (silence < 1 ? 5_000 : Math.max(...answers.filter(([asked, confirmed]) => confirmed - asked > 1_000).map(([, confirmed]) => confirmed)) + 1_500);

export const waiting = (answers: Answer[], ms: number) => answers.filter(([asked, confirmed]) => asked <= ms && confirmed > ms).length;

/** The longest time in which nobody was told yes, from the loss on. */
export function gap(answers: Answer[]): { from: number; to: number } {
  const times = [0, ...answers.map(([, confirmed]) => confirmed).filter((at) => at > 0)].sort((a, b) => a - b);
  let longest = { from: 0, to: 0 };
  for (let i = 1; i < times.length; i++) if (times[i] - times[i - 1] > longest.to - longest.from) longest = { from: times[i - 1], to: times[i] };
  return longest;
}

/** Which region the others go to once the hole is over. Any region can answer, so one answer says nothing: it is the one that gives the most. */
export function takesOver(answers: Answer[]): number {
  const { to } = gap(answers);
  const given = REGIONS.map((_, i) => answers.filter(([, confirmed, by]) => by === i && confirmed >= to).length);
  return given.indexOf(Math.max(...given));
}
