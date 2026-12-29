// Bank accounts, the money coming from them, and automatic top-ups (edge_api Wallet.bank).
import type { Money } from "@/lib/money";
import type { UserError } from "./checkout";

const MONEY = "{ amountMinor currency }";

export type BankAccount = {
  id: string;
  bankName: string;
  last4: string;
  accountType: string;
  // The bank refuses payments from it; another one is needed.
  blocked: boolean;
  // How much of a top-up from it is usable at once now, and the most that ever can be.
  instantLeft: Money;
  instantLimit: Money;
};

export type BankTopup = {
  id: string;
  status: "PENDING" | "SUCCEEDED" | "FAILED" | "RETURNED";
  amount: Money;
  createdAt: string;
  bankName: string | null;
  bankLast4: string | null;
  usableNow: Money;
  // Null until the bank payment has been accepted.
  arrivesOn: string | null;
  automatic: boolean;
  paymentAttempt: { id: string; failureMessage: string | null };
};

export type AutoTopUp = {
  // One of the two.
  bankAccountId: string | null;
  cardId: string | null;
  threshold: Money;
  amount: Money;
  monthlyCap: Money;
  paused: boolean;
  pausedReason: "returned" | "card_declined" | "card_removed" | null;
  reachedMonthlyCap: boolean;
};

export type BankFunding = {
  accounts: BankAccount[];
  arrivesOn: string;
  incoming: BankTopup[];
  // What the bank did not pay in the last days, when nothing had been added for it.
  unpaid: BankTopup[];
  held: Money;
  owed: Money;
  autoTopUp: AutoTopUp | null;
};

const TOPUP = `id status amount ${MONEY} createdAt bankName bankLast4 usableNow ${MONEY} arrivesOn automatic paymentAttempt { id failureMessage }`;
const AUTO = `bankAccountId cardId pausedReason threshold ${MONEY} amount ${MONEY} monthlyCap ${MONEY} paused reachedMonthlyCap`;

export const BANK_QUERY = `
  query Bank($currency: String) {
    viewer { id wallet(currency: $currency) { id bank {
      accounts { id bankName last4 accountType blocked instantLeft ${MONEY} instantLimit ${MONEY} }
      arrivesOn
      incoming { ${TOPUP} }
      unpaid { ${TOPUP} }
      held ${MONEY}
      owed ${MONEY}
      autoTopUp { ${AUTO} }
    } } }
  }
`;
export type BankData = { viewer: { id: string; wallet: { id: string; bank: BankFunding } } | null };

export const LINK_BANK_MUTATION = `
  mutation LinkBankAccount($input: LinkBankAccountInput!) {
    linkBankAccount(input: $input) { bankAccountId errors { code message } }
  }
`;
export type LinkBankData = { linkBankAccount: { bankAccountId: string | null; errors: UserError[] } };
export type LinkBankVariables = { input: { stripePaymentMethodId: string; idempotencyKey: string } };

export const REMOVE_BANK_MUTATION = `
  mutation RemoveBankAccount($input: RemoveBankAccountInput!) {
    removeBankAccount(input: $input) { errors { code message } }
  }
`;
export type RemoveBankData = { removeBankAccount: { errors: UserError[] } };

export const TOP_UP_FROM_BANK_MUTATION = `
  mutation TopUpFromBank($input: TopUpFromBankInput!) {
    topUpFromBank(input: $input) { topup { ${TOPUP} } errors { code message } }
  }
`;
export type TopUpFromBankData = { topUpFromBank: { topup: BankTopup | null; errors: UserError[] } };
export type TopUpFromBankVariables = { input: { bankAccountId: string; amountMinor: string; idempotencyKey: string } };

export const BANK_TOPUP_QUERY = `query BankTopup($id: ID!) { topup(id: $id) { ${TOPUP} } }`;
export type BankTopupData = { topup: BankTopup | null };

export const SET_AUTO_TOP_UP_MUTATION = `
  mutation SetAutoTopUp($input: SetAutoTopUpInput!) {
    setAutoTopUp(input: $input) { autoTopUp { ${AUTO} } errors { code message } }
  }
`;
export type SetAutoTopUpData = { setAutoTopUp: { autoTopUp: AutoTopUp | null; errors: UserError[] } };
export type SetAutoTopUpVariables = {
  input: { bankAccountId?: string; cardId?: string; thresholdMinor: string; amountMinor: string; monthlyCapMinor: string };
};

export const TURN_OFF_AUTO_TOP_UP_MUTATION = `
  mutation TurnOffAutoTopUp { turnOffAutoTopUp(input: {}) { errors { code message } } }
`;
export type TurnOffAutoTopUpData = { turnOffAutoTopUp: { errors: UserError[] } };
