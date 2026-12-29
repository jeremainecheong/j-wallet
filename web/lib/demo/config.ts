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

export const PERSONAS: Record<DemoRole, { name: string; title: string; home: string; pitch: string; enter: string }> = {
  buyer: {
    name: "Ines Calder",
    title: "The regular",
    home: "/wallet",
    pitch: "See how close the next free coffee is, scan a shop's code to pay, and look back over six months of regular haunts.",
    enter: "Open their wallet",
  },
  merchant: {
    name: "Fern & Field Coffee",
    title: "The shop",
    home: "/dashboard/rewards",
    pitch: "See who keeps coming back, what their free coffees cost, and what they spend. Then ring up a sale of your own.",
    enter: "Open the dashboard",
  },
  operator: {
    name: "Nadia Brook",
    title: "The back office",
    home: "/recon",
    pitch: "Look behind the counter: every payment checked for fraud, every dollar traced, every dispute followed to its end.",
    enter: "Open the console",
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
