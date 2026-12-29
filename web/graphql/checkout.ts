// Buyer checkout operations against edge_api's schema
// (ruby/edge_api/app/graphql, dumped to ruby/edge_api/schema.graphql).
import type { Money } from "@/lib/money";
import { ORDER_REWARD_FIELDS, REWARD_OUTCOME_FIELDS, type OrderReward, type RewardOutcome } from "./rewards";

export type OrderStatus = "CREATED" | "APPROVED" | "COMPLETED" | "VOIDED";
export type FundingKind = "WALLET" | "CARD" | "SPLIT";

export type Order = {
  id: string;
  merchantReference: string | null;
  // Who the buyer pays. Only order reads fill it; mutation results may not.
  merchantName?: string | null;
  amount: Money;
  status: OrderStatus;
  intent: "CAPTURE" | "AUTHORIZE";
  // The shop's page to go back to after paying, when it gave one.
  returnUrl?: string | null;
};

export type FundingOption = {
  kind: FundingKind;
  walletId: string | null;
  available: Money | null;
  // SPLIT only: the suggested legs (the whole balance, the card pays the rest).
  walletAmount?: Money | null;
  cardAmount?: Money | null;
  enabled: boolean;
  disabledReason: string | null;
};

export type FundingPlan = {
  id: string;
  status: string;
  walletAmount: Money;
  cardAmount: Money;
  failureCode: string | null;
};

export type UserError = { code: string; message: string };

export type Payment = { id: string; fundingKind: FundingKind; amount: Money };

export type CardPaymentStatus =
  | "PENDING"
  | "REQUIRES_ACTION"
  | "AUTHORIZED"
  | "CAPTURE_REQUESTED"
  | "CANCEL_REQUESTED"
  | "CAPTURED"
  | "DECLINED"
  | "CANCELED"
  | "UNKNOWN"
  | "FAILED";

export type PaymentAttempt = {
  id: string;
  status: CardPaymentStatus;
  amount: Money;
  clientSecret: string | null;
  failureMessage: string | null;
};

const ATTEMPT_FIELDS = `
  id
  status
  clientSecret
  failureMessage
  amount { amountMinor currency }
`;

export const PAYMENT_ATTEMPT_QUERY = `
  query PaymentAttempt($id: ID!) {
    paymentAttempt(id: $id) { ${ATTEMPT_FIELDS} }
  }
`;

export type PaymentAttemptData = { paymentAttempt: PaymentAttempt | null };

const ORDER_FIELDS = `
  id
  merchantReference
  merchantName
  status
  intent
  returnUrl
  amount { amountMinor currency }
`;

// Readable before sign-in: the checkout link shows what and whom you pay.
export const ORDER_PREVIEW_QUERY = `
  query OrderPreview($orderId: ID!) {
    orderPreview(orderId: $orderId) { ${ORDER_FIELDS} }
    orderReward(orderId: $orderId) { ${ORDER_REWARD_FIELDS} }
  }
`;

export type OrderPreviewData = { orderPreview: Order | null; orderReward: OrderReward | null };

export const CHECKOUT_QUERY = `
  query Checkout($orderId: ID!) {
    viewer { id }
    checkout(orderId: $orderId) {
      order { ${ORDER_FIELDS} }
      fundingOptions {
        kind
        walletId
        enabled
        disabledReason
        available { amountMinor currency }
        walletAmount { amountMinor currency }
        cardAmount { amountMinor currency }
      }
    }
    orderReward(orderId: $orderId) { ${ORDER_REWARD_FIELDS} }
  }
`;

export type CheckoutData = {
  viewer: { id: string } | null;
  checkout: { order: Order; fundingOptions: FundingOption[] } | null;
  orderReward: OrderReward | null;
};

export const APPROVE_ORDER_MUTATION = `
  mutation ApproveOrder($input: ApproveOrderInput!) {
    approveOrder(input: $input) {
      order { ${ORDER_FIELDS} }
      payment { id fundingKind amount { amountMinor currency } }
      paymentAttempt { ${ATTEMPT_FIELDS} }
      fundingPlan { id status failureCode walletAmount { amountMinor currency } cardAmount { amountMinor currency } }
      reward { ${REWARD_OUTCOME_FIELDS} }
      errors { code message }
    }
  }
`;

export type ApproveOrderData = {
  approveOrder: {
    order: Order | null;
    payment: Payment | null;
    paymentAttempt: PaymentAttempt | null;
    fundingPlan?: FundingPlan | null;
    reward?: RewardOutcome | null;
    errors: UserError[];
  };
};

export type ApproveOrderVariables = {
  input: {
    orderId: string;
    fundingKind: FundingKind;
    idempotencyKey: string;
    stripePaymentMethodId?: string;
    savedPaymentMethodId?: string;
    walletAmountMinor?: string;
    // WALLET: the reward the buyer was shown, all of it or none.
    rewardMinor?: string;
  };
};

export const DEMO_SIGN_IN_MUTATION = `
  mutation DemoSignIn($input: DemoSignInInput!) {
    demoSignIn(input: $input) {
      token
      viewer { id }
    }
  }
`;

export type DemoSignInData = { demoSignIn: { token: string; viewer: { id: string } } };
export type DemoSignInVariables = { input: { buyerId?: string } };
