// Buyer wallet operations against edge_api's schema
// (ruby/edge_api/app/graphql, dumped to ruby/edge_api/schema.graphql).
import type { Money } from "@/lib/money";
import type { PaymentAttempt, UserError } from "./checkout";

export type Wallet = { id: string; currency: string; available: Money };

const WALLET_FIELDS = `id currency available { amountMinor currency }`;

export type ActivityKind =
  | "TEST_FUNDS"
  | "CARD_TOP_UP"
  | "TRANSFER_SENT"
  | "TRANSFER_RECEIVED"
  | "ORDER_PAYMENT"
  | "PAYMENT_RELEASED"
  | "REFUND"
  | "CARD_PAYMENT"
  | "CARD_REFUND"
  | "PREPAID_PAYMENT"
  | "PREPAID_REFUND"
  | "BANK_TOP_UP"
  | "TOP_UP_RETURNED"
  | "OWED_REPAID"
  | "POT_DEPOSIT"
  | "POT_WITHDRAWAL"
  | "ROUND_UP"
  | "OTHER";

// One movement of the balance, from the ledger. amount is signed.
export type ActivityEntry = {
  id: string;
  kind: ActivityKind;
  amount: Money;
  createdAt: string;
  orderId: string | null;
  orderReference: string | null;
  merchantName: string | null;
  counterpartyId: string | null;
  // TRANSFER_SENT / TRANSFER_RECEIVED when the other buyer signed in with an email.
  counterpartyEmail: string | null;
  // CARD_PAYMENT or CARD_REFUND with a saved card.
  cardBrand: string | null;
  cardLast4: string | null;
  // BANK_TOP_UP, or TOP_UP_RETURNED when it came from a bank.
  bankName: string | null;
  bankLast4: string | null;
  // CARD_REFUND still on its way to the card.
  pending: boolean;
  // The part of the purchase, or of its refund, that a shop's reward covered.
  reward: Money | null;
  // What a transfer was for: the money request it paid, or the plan it came from.
  note: string | null;
  // A transfer its sender had planned ahead.
  planned: boolean;
  // The savings pot money went into or came out of.
  potName: string | null;
  // Its entry in the books. Card payments have only their order.
  journalId: string | null;
};

export type ActivityPage = { entries: ActivityEntry[]; nextCursor: string | null };

export const ACTIVITY_FIELDS = `entries { id kind amount { amountMinor currency } createdAt orderId orderReference merchantName counterpartyId counterpartyEmail cardBrand cardLast4 bankName bankLast4 pending note planned potName journalId reward { amountMinor currency } } nextCursor`;

export const WALLET_QUERY = `
  query Wallet($currency: String) {
    viewer { id email wallet(currency: $currency) { ${WALLET_FIELDS} activity(first: 5) { ${ACTIVITY_FIELDS} } } }
  }
`;

export type WalletData = {
  viewer: { id: string; email: string | null; wallet: Wallet & { activity: ActivityPage } } | null;
};

export const ACTIVITY_QUERY = `
  query WalletActivity($currency: String, $first: Int, $after: String) {
    viewer { id wallet(currency: $currency) { id activity(first: $first, after: $after) { ${ACTIVITY_FIELDS} } } }
  }
`;

export type ActivityData = { viewer: { id: string; wallet: { id: string; activity: ActivityPage } } | null };
export type ActivityVariables = { currency: string; first: number; after?: string | null };

// The first page the wallet reads: enough for the week's spending and recent people. 50 is the server's largest page.
export const historyVariables = (currency: string): ActivityVariables => ({ currency, first: 50, after: null });

export const ADD_TEST_FUNDS_MUTATION = `
  mutation AddTestFunds($input: AddTestFundsInput!) {
    addTestFunds(input: $input) { wallet { ${WALLET_FIELDS} } errors { code message } }
  }
`;

export type WalletMove = { amountMinor: string; currency: string; idempotencyKey: string };
export type AddTestFundsData = { addTestFunds: { wallet: Wallet | null; errors: UserError[] } };

export const SEND_MONEY_MUTATION = `
  mutation SendMoney($input: SendMoneyInput!) {
    sendMoney(input: $input) { transferId wallet { ${WALLET_FIELDS} } errors { code message } }
  }
`;

export type SendMoneyData = { sendMoney: { transferId: string | null; wallet: Wallet | null; errors: UserError[] } };

const TOPUP_FIELDS = `
  id
  status
  walletId
  amount { amountMinor currency }
  paymentAttempt { id status clientSecret failureMessage amount { amountMinor currency } }
`;

export type TopupStatus = "PENDING" | "SUCCEEDED" | "FAILED" | "RETURNED";
export type Topup = {
  id: string;
  status: TopupStatus;
  walletId: string;
  amount: Money;
  paymentAttempt: PaymentAttempt;
};

export const TOP_UP_WALLET_MUTATION = `
  mutation TopUpWallet($input: TopUpWalletInput!) {
    topUpWallet(input: $input) { topup { ${TOPUP_FIELDS} } errors { code message } }
  }
`;

export type TopUpWalletVariables = {
  input: WalletMove & ({ stripePaymentMethodId: string } | { savedPaymentMethodId: string });
};
export type TopUpWalletData = { topUpWallet: { topup: Topup | null; errors: UserError[] } };

export const TOPUP_QUERY = `
  query Topup($id: ID!) { topup(id: $id) { ${TOPUP_FIELDS} } }
`;

export type TopupData = { topup: Topup | null };
