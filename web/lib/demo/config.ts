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

export const PERSONAS: Record<DemoRole, { name: string; title: string; home: string; pitch: string; /** What they came to see: their pages with the most to find. */ tries: { text: string; href: string }[] }> = {
  buyer: {
    name: "Ines Calder",
    title: "a customer",
    home: "/wallet",
    pitch: "A wallet with six months of buying in it.",
    tries: [
      { text: "Order ahead from the shop", href: "/s/fern-and-field" },
      { text: "Split a bill with friends", href: "/wallet?view=requests" },
      { text: "See where the money went", href: "/wallet?view=spending" },
      { text: "Put something aside", href: "/wallet?view=pots" },
    ],
  },
  merchant: {
    name: "Fern & Field",
    title: "the shop",
    home: "/dashboard/rewards",
    pitch: "The dashboard and the till: sales, regulars, rewards.",
    tries: [
      { text: "Ring up a sale at the till", href: "/till" },
      { text: "Find the regulars who stopped coming", href: "/dashboard/customers" },
      { text: "See what a month left over", href: "/dashboard/reports" },
      { text: "Trace a payout to its sales", href: "/dashboard/payouts" },
    ],
  },
  operator: {
    name: "Nadia Brook",
    title: "the back office",
    home: "/recon",
    pitch: "Fraud, disputes, and where every dollar went.",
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

// The first word of every address that is somebody's. The other pages are nobody's.
const PAGES: Record<DemoRole, readonly string[]> = {
  merchant: ["dashboard", "till"],
  operator: ["risk", "recon", "disputes", "ledger", "audit", "ops", "customers", "help-desk", "incidents", "features", "personal-data"],
  buyer: ["wallet", "checkout", "t", "inbox"],
};

export const roleAt = (pathname: string): DemoRole | null => DEMO_ROLES.find((role) => PAGES[role].includes(pathname.split("/")[1])) ?? null;

/** The same question, for a script that runs before any of this is there. */
export const SOMEBODYS = new RegExp(`^/(${DEMO_ROLES.flatMap((role) => PAGES[role]).join("|")})(/|$)`);
