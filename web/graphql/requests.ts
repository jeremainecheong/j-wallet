// Money requests and split bills against edge_api's schema.
import type { Money } from "@/lib/money";
import type { UserError } from "./checkout";
import type { Wallet } from "./wallet";

export type RequestStatus = "OPEN" | "PAID" | "DECLINED" | "CANCELED" | "SETTLED" | "EXPIRED";

// A request as the person asked sees it.
export type MoneyRequest = {
  id: string;
  amount: Money;
  total: Money;
  note: string;
  merchantName: string | null;
  requesterId: string;
  requesterEmail: string;
  payerHint: string;
  status: RequestStatus;
  forViewer: boolean;
  // The viewer has sent this person money before.
  known: boolean;
  createdAt: string;
  expiresAt: string;
};

export type AskShare = {
  id: string;
  email: string;
  amount: Money;
  status: RequestStatus;
  expiresAt: string;
  resolvedAt: string | null;
  // When a reminder may be sent; null when none can.
  remindFrom: string | null;
};

// What the viewer asked for: one bill and everyone's answer.
export type MoneyAsk = {
  id: string;
  total: Money;
  ownShare: Money;
  note: string;
  merchantName: string | null;
  orderId: string | null;
  createdAt: string;
  shares: AskShare[];
};

export type AskPage = { entries: MoneyAsk[]; nextCursor: string | null };

const MONEY = `{ amountMinor currency }`;
const REQUEST_FIELDS = `id amount ${MONEY} total ${MONEY} note merchantName requesterId requesterEmail payerHint status forViewer known createdAt expiresAt`;
const ASK_FIELDS = `id total ${MONEY} ownShare ${MONEY} note merchantName orderId createdAt shares { id email amount ${MONEY} status expiresAt resolvedAt remindFrom }`;
const ERRORS = `errors { code message }`;

export const REQUESTS_QUERY = `
  query MoneyRequests {
    viewer { id moneyRequests { ${REQUEST_FIELDS} } moneyAsks(first: 20) { entries { ${ASK_FIELDS} } nextCursor } }
  }
`;
export type RequestsData = { viewer: { id: string; moneyRequests: MoneyRequest[]; moneyAsks: AskPage } | null };

export const ASKS_QUERY = `
  query MoneyAsks($after: String) { viewer { id moneyAsks(first: 20, after: $after) { entries { ${ASK_FIELDS} } nextCursor } } }
`;
export type AsksData = { viewer: { id: string; moneyAsks: AskPage } | null };

export const REQUEST_QUERY = `
  query MoneyRequest($id: ID!) {
    moneyRequest(id: $id) { ${REQUEST_FIELDS} }
    viewer { id email wallet { id currency available ${MONEY} } }
  }
`;
export type RequestData = { moneyRequest: MoneyRequest | null; viewer: { id: string; email: string | null; wallet: Wallet } | null };

export const REQUEST_MONEY_MUTATION = `
  mutation RequestMoney($input: RequestMoneyInput!) { requestMoney(input: $input) { ask { ${ASK_FIELDS} } ${ERRORS} } }
`;
export type RequestMoneyInput = {
  totalMinor: string;
  currency: string;
  ownShareMinor: string;
  shares: { email: string; amountMinor: string }[];
  note: string;
  orderId?: string;
  idempotencyKey: string;
};
export type RequestMoneyData = { requestMoney: { ask: MoneyAsk | null; errors: UserError[] } };

export const PAY_REQUEST_MUTATION = `
  mutation PayMoneyRequest($input: PayMoneyRequestInput!) {
    payMoneyRequest(input: $input) { transferId request { ${REQUEST_FIELDS} } wallet { id currency available ${MONEY} } ${ERRORS} }
  }
`;
export type PayRequestData = {
  payMoneyRequest: { transferId: string | null; request: MoneyRequest | null; wallet: Wallet | null; errors: UserError[] };
};

export const DECLINE_REQUEST_MUTATION = `
  mutation DeclineMoneyRequest($input: DeclineMoneyRequestInput!) { declineMoneyRequest(input: $input) { request { ${REQUEST_FIELDS} } ${ERRORS} } }
`;
export type DeclineRequestData = { declineMoneyRequest: { request: MoneyRequest | null; errors: UserError[] } };

export const REMIND_MUTATION = `
  mutation RemindMoneyRequest($input: RemindMoneyRequestInput!) { answer: remindMoneyRequest(input: $input) { ask { ${ASK_FIELDS} } ${ERRORS} } }
`;
export const CLOSE_MUTATION = `
  mutation CloseMoneyRequests($input: CloseMoneyRequestsInput!) { answer: closeMoneyRequests(input: $input) { ask { ${ASK_FIELDS} } ${ERRORS} } }
`;
export type AskAnswerData = { answer: { ask: MoneyAsk | null; errors: UserError[] } };

export type BlockedPerson = { id: string; email: string };
export const BLOCKED_QUERY = `query BlockedRequesters { viewer { id blockedRequesters { id email } } }`;
export type BlockedData = { viewer: { id: string; blockedRequesters: BlockedPerson[] } | null };
export const UNBLOCK_MUTATION = `
  mutation UnblockRequester($input: UnblockRequesterInput!) { unblockRequester(input: $input) { blockedRequesters { id email } ${ERRORS} } }
`;
export type UnblockData = { unblockRequester: { blockedRequesters: BlockedPerson[] | null; errors: UserError[] } };
