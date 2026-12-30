// The demo's pages and controls exist only in a build made for it (`make demo`). Any other build leaves them out.
export const demoEnabled = process.env.NEXT_PUBLIC_JWALLET_DEMO === "1";

export type DemoRole = "buyer" | "merchant" | "operator";
export const DEMO_ROLES = ["buyer", "merchant", "operator"] as const satisfies readonly DemoRole[];

export type DemoStatus = { state: "building" | "ready" | "failed"; percent: number; step: string };

export type DemoEvent = {
  id: number;
  kind: "payment" | "booking" | "declined" | "topup" | "transfer" | "refund";
  /** Unix seconds. */
  at: number;
  buyer: string;
  amount: number;
  shop?: string;
  to?: string;
  item?: string;
};

/** shared: strangers are in the same world, so nobody gets to start it over. */
export type DemoLive = DemoStatus & { shared: boolean; cursor: number; events: DemoEvent[] };

export const PERSONAS: Record<DemoRole, { name: string; title: string; home: string; pitch: string; enter: string; /** What they came to see: their pages with the most to find. */ tries: { text: string; href: string }[] }> = {
  buyer: {
    name: "Ines Calder",
    title: "The regular",
    home: "/wallet",
    pitch: "See how close the next free visit is, scan a shop's code to pay, and look back over six months of regular haunts.",
    enter: "Open their wallet",
    tries: [
      { text: "Order ahead from the shop", href: "/s/fern-and-field" },
      { text: "Split a bill with friends", href: "/wallet?view=requests" },
      { text: "See where the money went", href: "/wallet?view=spending" },
      { text: "Put something aside", href: "/wallet?view=pots" },
    ],
  },
  merchant: {
    name: "Fern & Field",
    title: "The shop",
    home: "/dashboard/rewards",
    pitch: "See who keeps coming back, what their rewards cost, and what they spend. Then ring up a sale of your own.",
    enter: "Open the dashboard",
    tries: [
      { text: "Ring up a sale at the till", href: "/till" },
      { text: "Find the regulars who stopped coming", href: "/dashboard/customers" },
      { text: "See what a month left over", href: "/dashboard/reports" },
      { text: "Trace a payout to its sales", href: "/dashboard/payouts" },
    ],
  },
  operator: {
    name: "Nadia Brook",
    title: "The back office",
    home: "/recon",
    pitch: "Look behind the counter: every payment checked for fraud, every dollar traced, every dispute followed to its end.",
    enter: "Open the console",
    tries: [
      { text: "Read what gave a thief away", href: "/risk?view=settled" },
      { text: "Try a new fraud rule on six months", href: "/risk/rules" },
      { text: "Find what the bank and the books disagree on", href: "/recon" },
      { text: "Look any customer up", href: "/customers" },
    ],
  },
};

// What everybody at the demo shop's tills types (ruby/demo's Crew).
export const demoPin = (shop: string) => (demoEnabled && shop === PERSONAS.merchant.name ? "1234" : undefined);

// Whose view a page belongs to, or null for pages that are nobody's.
export function roleAt(pathname: string): DemoRole | null {
  const first = pathname.split("/")[1];
  if (["dashboard", "till"].includes(first)) return "merchant";
  if (["risk", "recon", "disputes", "ledger", "audit", "ops", "customers", "help-desk", "incidents", "personal-data"].includes(first)) return "operator";
  if (["wallet", "checkout", "t", "inbox"].includes(first)) return "buyer";
  return null;
}
