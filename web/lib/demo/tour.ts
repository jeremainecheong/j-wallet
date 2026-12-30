import type { DemoRole } from "./config";

// One sale, followed from the customer to the shop to the back office. The visitor pays it; everything after that is where
// the same sale can be seen next.

export type Tour = { orderId: string; paymentId: string | null; step: number };

export type Step = {
  /** Whose eyes to see it through. null: a page for anybody. */
  role: DemoRole | null;
  /** Where it is seen. */
  at: (tour: Tour) => string;
  title: string;
  text: string;
  /** What the button to the next step says. */
  next: string;
};

export const STEPS: readonly Step[] = [
  {
    role: "buyer",
    at: ({ orderId }) => `/checkout/${orderId}`,
    title: "You are Ines, buying a vase",
    text: "Pay the way you like. Your balance is quickest.",
    next: "See it as the shop",
  },
  {
    role: "merchant",
    at: ({ orderId }) => `/dashboard/orders/${orderId}`,
    title: "Now you are the shop",
    text: "The sale you just made is on their screen already. From here they could give the money back.",
    next: "Look behind the counter",
  },
  {
    role: "operator",
    at: ({ paymentId }) => `/ledger?q=${paymentId}`,
    title: "Now you are the back office",
    text: "Where every cent of it went, our fee as well. What comes in and what goes out have to be the same.",
    next: "Try to change it",
  },
  {
    role: null,
    at: () => "/books",
    title: "Nobody can change it any more",
    text: "Your sale is in the sealed record now. Further down you can try to change the past, and see who notices.",
    next: "Finish",
  },
];

const KEY = "jwallet.demo.tour";
const CHANGED = "jwallet:tour";

/** What was kept, or null when it is not a tour. */
export function parseTour(kept: string | null): Tour | null {
  try {
    const { orderId, paymentId, step } = JSON.parse(kept ?? "null") as Partial<Tour>;
    if (typeof orderId !== "string" || !Number.isInteger(step) || !STEPS[step!]) return null;
    return { orderId, paymentId: typeof paymentId === "string" ? paymentId : null, step: step! };
  } catch {
    return null;
  }
}

// Kept for this tab: another tab may look around on its own.
let text: string | null = null;
let tour: Tour | null = null;

export function currentTour(): Tour | null {
  let kept: string | null = null;
  try {
    kept = window.sessionStorage.getItem(KEY);
  } catch {
    kept = text; // no storage here, so it lasts as long as the page
  }
  if (kept !== text) [text, tour] = [kept, parseTour(kept)];
  return tour;
}

export function keepTour(next: Tour | null): void {
  text = next && JSON.stringify(next);
  tour = next;
  try {
    if (text) window.sessionStorage.setItem(KEY, text);
    else window.sessionStorage.removeItem(KEY);
  } catch {
    // Kept in memory above.
  }
  window.dispatchEvent(new Event(CHANGED));
}

export function onTour(changed: () => void): () => void {
  window.addEventListener(CHANGED, changed);
  return () => window.removeEventListener(CHANGED, changed);
}
