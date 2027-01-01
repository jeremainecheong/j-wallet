// A number drawn from a name: the same name always gives the same one, so a shop's or a person's tile looks the same on every
// screen.

export function hash(text: string): number {
  let h = 2166136261;
  for (let i = 0; i < text.length; i++) h = Math.imul(h ^ text.charCodeAt(i), 16777619);
  // A final mix, so names that differ only at the end still look nothing alike.
  h = Math.imul(h ^ (h >>> 15), 2246822507);
  h = Math.imul(h ^ (h >>> 13), 3266489909);
  return (h ^ (h >>> 16)) >>> 0;
}

export const FINISHES = ["silver", "graphite", "pearl", "ink"] as const;
export type Finish = (typeof FINISHES)[number];

export function finishFor(name: string): Finish {
  return FINISHES[(hash(name) >>> 17) % FINISHES.length];
}
