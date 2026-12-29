// The wallet month by month (edge_api Wallet.statements), and everything that moved between two moments.
import type { Money } from "@/lib/money";
import { ACTIVITY_FIELDS, type ActivityKind, type ActivityPage } from "./wallet";

// month: "2027-01". startsAt and endsAt are its first moment and the first of the month after.
export type StatementMonth = {
  month: string;
  startsAt: string;
  endsAt: string;
  opening: Money;
  closing: Money;
  moneyIn: Money;
  moneyOut: Money;
  // What pots held at the end.
  saved: Money;
};

const MONEY = "{ amountMinor currency }";

export const STATEMENTS_QUERY = `
  query Statements($currency: String!, $timeZone: String!) {
    viewer { id email wallet(currency: $currency) { id statements(timeZone: $timeZone) {
      month startsAt endsAt opening ${MONEY} closing ${MONEY} moneyIn ${MONEY} moneyOut ${MONEY} saved ${MONEY}
    } } }
  }
`;
export type StatementsVariables = { currency: string; timeZone: string };
export type StatementsData = { viewer: { id: string; email: string | null; wallet: { id: string; statements: StatementMonth[] } } | null };

export const FIND_ACTIVITY_QUERY = `
  query FindActivity($currency: String!, $first: Int, $after: String, $search: String, $kinds: [WalletActivityKind!], $from: ISO8601DateTime, $before: ISO8601DateTime) {
    viewer { id wallet(currency: $currency) { id activity(first: $first, after: $after, search: $search, kinds: $kinds, from: $from, before: $before) { ${ACTIVITY_FIELDS} } } }
  }
`;
export type FindActivityVariables = {
  currency: string;
  first?: number;
  after?: string | null;
  search?: string;
  kinds?: readonly ActivityKind[];
  from?: string | null;
  before?: string | null;
};
export type FindActivityData = { viewer: { id: string; wallet: { id: string; activity: ActivityPage } } | null };
