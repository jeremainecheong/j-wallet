// The guided way through the demo (/demo/start): a few small things to do, one after the other.

export const ACTS = [
  { slug: "pay", name: "Pay once", says: "Watch one payment go through every part." },
  { slug: "rush", name: "Pay 500 times at once", says: "See if a single cent goes missing." },
  { slug: "cheat", name: "Try to cheat", says: "Change a payment that is already made." },
  { slug: "move", name: "Move the shop", says: "To another database, while it sells." },
] as const;
export type Act = (typeof ACTS)[number]["slug"];

export const END = "end";
export const startOf = (slug: Act | typeof END) => `/demo/start/${slug}`;

/** Where the next button leads, and what it says. */
export function after(slug: Act): { href: string; text: string } {
  const next = ACTS[ACTS.findIndex((act) => act.slug === slug) + 1];
  return next ? { href: startOf(next.slug), text: `Next: ${next.name.toLowerCase()}` } : { href: startOf(END), text: "Finish" };
}
