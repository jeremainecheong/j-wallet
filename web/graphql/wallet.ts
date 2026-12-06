// Buyer wallet operations against edge_api's schema
// (ruby/edge_api/app/graphql, dumped to ruby/edge_api/schema.graphql).
import type { Money } from "@/lib/money";
import type { PaymentAttempt, UserError } from "./checkout";

export type Wallet = { id: string; currency: string; available: Money };

const WALLET_FIELDS = `id currency available { amountMinor currency }`;

export const WALLET_QUERY = `
  query Wallet($currency: String) {
    viewer { id email wallet(currency: $currency) { ${WALLET_FIELDS} } }
  }
`;

export type WalletData = { viewer: { id: string; email: string | null; wallet: Wallet } | null };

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

export type TopupStatus = "PENDING" | "SUCCEEDED" | "FAILED";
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
