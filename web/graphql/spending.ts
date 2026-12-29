// What the buyer paid shops, by month and shop, and their budgets (edge_api Wallet.spending).
import type { Money } from "@/lib/money";
import type { UserError } from "./checkout";

export type ShopSpending = { merchantId: string; merchantName: string; amount: Money; purchases: number };
// month: "2027-01"
export type SpendingMonth = { month: string; amount: Money; purchases: number; shops: ShopSpending[] };
// merchantId is null for the budget on everything.
export type Budget = { merchantId: string | null; merchantName: string | null; amount: Money; spent: Money };
export type Spending = { months: SpendingMonth[]; budgets: Budget[] };

const MONEY = "{ amountMinor currency }";

export const SPENDING_QUERY = `
  query Spending($currency: String!, $timeZone: String!) {
    viewer { id wallet(currency: $currency) { id spending(timeZone: $timeZone) {
      months { month amount ${MONEY} purchases shops { merchantId merchantName amount ${MONEY} purchases } }
      budgets { merchantId merchantName amount ${MONEY} spent ${MONEY} }
    } } }
  }
`;
export type SpendingVariables = { currency: string; timeZone: string };
export type SpendingData = { viewer: { id: string; wallet: { id: string; spending: Spending } } | null };

export const SET_BUDGET_MUTATION = `
  mutation SetBudget($input: SetBudgetInput!) { answer: setBudget(input: $input) { errors { code message } } }
`;
export type SetBudgetInput = { merchantId?: string; amountMinor: string; timeZone: string };
export type SetBudgetData = { answer: { errors: UserError[] } };
