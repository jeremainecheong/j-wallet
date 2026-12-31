// Banknote engraving drawn from a name: the same name always gives the same rosette, so a shop's coin and a card's
// back look the same on every screen. Pure maths, no images.

export function hash(text: string): number {
  let h = 2166136261;
  for (let i = 0; i < text.length; i++) h = Math.imul(h ^ text.charCodeAt(i), 16777619);
  // A final mix, so names that differ only at the end still look nothing alike.
  h = Math.imul(h ^ (h >>> 15), 2246822507);
  h = Math.imul(h ^ (h >>> 13), 3266489909);
  return (h ^ (h >>> 16)) >>> 0;
}

export type Rosette = { petals: number; turns: number; depth: number };

const gcd = (a: number, b: number): number => (b === 0 ? a : gcd(b, a % b));

export function rosetteFor(name: string): Rosette {
  const h = hash(name);
  const turns = 3 + (h % 4);
  let petals = 11 + ((h >>> 4) % 13);
  // Coprime, or the line closes early and the lattice loses its weave.
  while (gcd(petals, turns) !== 1) petals += 1;
  return { petals, turns, depth: 0.16 + ((h >>> 9) % 9) / 50 };
}

const cache = new Map<string, string>();

// One unbroken line that winds `turns` times and crosses itself into a lattice, centred on 0,0.
export function rosettePath({ petals, turns, depth }: Rosette, radius: number, perPetal = 10): string {
  const key = `${petals}/${turns}/${depth}/${radius}/${perPetal}`;
  const known = cache.get(key);
  if (known) return known;
  const steps = petals * perPetal;
  let d = "";
  for (let i = 0; i < steps; i++) {
    const t = (i / steps) * Math.PI * 2;
    const r = radius * (1 - depth + depth * Math.cos(petals * t));
    d += `${i === 0 ? "M" : "L"}${(r * Math.cos(turns * t)).toFixed(1)} ${(r * Math.sin(turns * t)).toFixed(1)}`;
  }
  d += "Z";
  if (cache.size > 400) cache.clear();
  cache.set(key, d);
  return d;
}

export const FINISHES = ["silver", "graphite", "pearl", "ink"] as const;
export type Finish = (typeof FINISHES)[number];

export function finishFor(name: string): Finish {
  return FINISHES[(hash(name) >>> 17) % FINISHES.length];
}

// How the machine that cuts a struck coin is set for a name (components/coin): waves around the middle, and
// how far they lean as they travel out.
export type Die = { petals: number; twist: number };

export function dieFor(name: string): Die {
  const h = hash(name);
  return { petals: rosetteFor(name).petals, twist: ((h >>> 20) & 1 ? 1 : -1) * (6 + ((h >>> 13) % 8)) };
}
