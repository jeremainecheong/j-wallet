// Every page a signed-in person can open from the menus.
export const PAGES = {
  buyer: [
    "/wallet",
    "/wallet?view=activity",
    "/wallet?view=requests",
    "/wallet?view=pots",
    "/wallet?view=planned",
    "/wallet?view=spending",
    "/wallet?view=cards",
    "/wallet?view=account",
    "/wallet/verify",
  ],
  merchant: [
    "/dashboard",
    "/dashboard/links",
    "/dashboard/subscriptions",
    "/dashboard/website",
    "/dashboard/invoices",
    "/dashboard/invoices?kind=quote",
    "/dashboard/invoices/new",
    "/dashboard/payouts",
    "/dashboard/rewards",
    "/dashboard/discounts",
    "/dashboard/disputes",
    "/dashboard/webhooks",
    "/dashboard/api-keys",
    "/dashboard/team",
    "/dashboard/locations",
    "/dashboard/staff",
    "/dashboard/staff/hours",
    "/dashboard/billing",
    "/dashboard/settings",
    "/till",
    "/till/sales",
    "/till/day",
    "/till/day/closings",
    "/till/close",
    "/till/items",
  ],
  operator: ["/customers", "/recon", "/disputes", "/ledger", "/audit"],
} as const;

// Pages with an id in their address: the first link that starts like this on
// the list they are opened from.
export const OPENED_FROM: { role: keyof typeof PAGES; list: string; link: string }[] = [
  { role: "merchant", list: "/dashboard", link: "/dashboard/orders/" },
  { role: "merchant", list: "/dashboard/invoices?status=paid", link: "/dashboard/invoices/" },
  { role: "merchant", list: "/dashboard/payouts", link: "/dashboard/payouts/" },
  { role: "buyer", list: "/wallet", link: "/subscriptions/" },
  { role: "merchant", list: "/dashboard/subscriptions", link: "/dashboard/subscriptions/plans/" },
  { role: "merchant", list: "/dashboard/subscriptions", link: "/dashboard/subscriptions/people/" },
  { role: "merchant", list: "/dashboard/webhooks", link: "/dashboard/webhooks/" },
];
