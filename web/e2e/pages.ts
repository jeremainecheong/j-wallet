// Every page a signed-in person can open from the menus.
export const PAGES = {
  buyer: ["/wallet", "/wallet?view=activity", "/wallet?view=requests", "/wallet?view=cards", "/wallet?view=account", "/wallet/verify"],
  merchant: ["/dashboard", "/dashboard/links", "/dashboard/payouts", "/dashboard/rewards", "/dashboard/disputes", "/dashboard/webhooks", "/dashboard/api-keys", "/dashboard/team", "/dashboard/billing", "/dashboard/settings", "/till", "/till/sales", "/till/day", "/till/items"],
  operator: ["/recon", "/disputes", "/ledger", "/audit"],
} as const;
