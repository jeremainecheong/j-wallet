// Buyer checkout operations against edge_api's schema
// (ruby/edge_api/app/graphql, dumped to ruby/edge_api/schema.graphql).
import type { Money } from "@/lib/money";
import { ORDER_REWARD_FIELDS, REWARD_OUTCOME_FIELDS, type OrderReward, type RewardOutcome } from "./rewards";

export type OrderStatus = "CREATED" | "APPROVED" | "COMPLETED" | "VOIDED";
export type FundingKind = "WALLET" | "CARD" | "SPLIT";

// A code from the shop and what it took off. An order's amount is what is left.
export type OrderDiscount = { code: string; amount: Money };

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
  // Set when it was made from a payment link; merchantReference is then what the link sells.
  paymentLinkId?: string | null;
  // Set when it buys money to spend at the shop later, a gift card or a deal, named by merchantReference. No codes.
  prepaidKind?: "GIFT_CARD" | "DEAL" | null;
  // Set when it pays an invoice, which is owed as written: no codes.
  invoiceId?: string | null;
  discount?: OrderDiscount | null;
  // The part of the amount that a gift card or a deal covers. The rest is left to pay.
  prepaid?: Money | null;
  // The tax inside the amount, by rate. Only when the order is read by itself.
  taxes?: TaxLine[];
  taxNumber?: string | null;
};

export type TaxLine = { name: string; percentPpm: number; amount: Money };
export const TAX_FIELDS = `taxes { name percentPpm amount { amountMinor currency } } taxNumber`;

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
  | "PROCESSING"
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
  // What the card is charged. reward is what the shop's reward covers besides it.
  amount: Money;
  reward?: Money | null;
  clientSecret: string | null;
  failureMessage: string | null;
};

export const ATTEMPT_FIELDS = `
  id
  status
  clientSecret
  failureMessage
  amount { amountMinor currency }
  reward { amountMinor currency }
`;

export const PAYMENT_ATTEMPT_QUERY = `
  query PaymentAttempt($id: ID!) {
    paymentAttempt(id: $id) { ${ATTEMPT_FIELDS} }
  }
`;

export type PaymentAttemptData = { paymentAttempt: PaymentAttempt | null };

// The same for a payment made without an account.
export const GUEST_PAYMENT_QUERY = `
  query GuestPayment($token: String!) {
    guestPayment(token: $token) { ${ATTEMPT_FIELDS} }
  }
`;

export type GuestPaymentData = { guestPayment: PaymentAttempt | null };

export const ORDER_FIELDS = `
  id
  merchantReference
  merchantName
  status
  intent
  returnUrl
  paymentLinkId
  invoiceId
  prepaidKind
  amount { amountMinor currency }
  discount { code amount { amountMinor currency } }
  prepaid { amountMinor currency }
`;

// Readable before sign-in: the checkout link shows what and whom you pay.
export const ORDER_PREVIEW_QUERY = `
  query OrderPreview($orderId: ID!) {
    orderPreview(orderId: $orderId) { ${ORDER_FIELDS} ${TAX_FIELDS} }
    orderReward(orderId: $orderId) { ${ORDER_REWARD_FIELDS} }
    orderPrepaid(orderId: $orderId) { amountMinor currency }
  }
`;

// orderPrepaid: before sign-in, what is on the gift cards somebody put on this order.
export type OrderPreviewData = { orderPreview: Order | null; orderReward: OrderReward | null; orderPrepaid: Money | null };

export const CHECKOUT_QUERY = `
  query Checkout($orderId: ID!) {
    viewer { id }
    checkout(orderId: $orderId) {
      order { ${ORDER_FIELDS} ${TAX_FIELDS} }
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
    orderPrepaid(orderId: $orderId) { amountMinor currency }
  }
`;

export type CheckoutData = {
  viewer: { id: string } | null;
  checkout: { order: Order; fundingOptions: FundingOption[] } | null;
  orderReward: OrderReward | null;
  // What the buyer paid the shop ahead and can spend on this order.
  orderPrepaid: Money | null;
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
    // Spend first what the buyer paid the shop ahead.
    usePrepaid?: boolean;
    // What the buyer was shown is left to pay. Another price is refused.
    expectedMinor: string;
  };
};

export const PAY_AS_GUEST_MUTATION = `
  mutation PayAsGuest($input: PayAsGuestInput!) {
    payAsGuest(input: $input) {
      order { ${ORDER_FIELDS} }
      paymentAttempt { ${ATTEMPT_FIELDS} }
      guestToken
      errors { code message }
    }
  }
`;

export type PayAsGuestData = {
  payAsGuest: { order: Order | null; paymentAttempt: PaymentAttempt | null; guestToken: string | null; errors: UserError[] };
};

export type PayAsGuestVariables = {
  input: { orderId: string; stripePaymentMethodId: string; receiptEmail?: string; expectedMinor: string; idempotencyKey: string };
};

// For an order that gift cards and deals cover completely.
export const PAY_WITH_PREPAID_MUTATION = `
  mutation PayWithPrepaid($input: PayWithPrepaidInput!) {
    payWithPrepaid(input: $input) { order { ${ORDER_FIELDS} } paymentId errors { code message } }
  }
`;

export type PayWithPrepaidData = { payWithPrepaid: { order: Order | null; paymentId: string | null; errors: UserError[] } };
export type PayWithPrepaidVariables = { input: { orderId: string; expectedMinor: string; receiptEmail?: string; idempotencyKey: string } };

export const APPLY_CODE_MUTATION = `
  mutation ApplyCode($input: ApplyCodeInput!) {
    applyCode(input: $input) { giftCard order { ${ORDER_FIELDS} ${TAX_FIELDS} } errors { code message } }
  }
`;

export const REMOVE_CODE_MUTATION = `
  mutation RemoveCode($input: RemoveCodeInput!) {
    removeCode(input: $input) { order { ${ORDER_FIELDS} ${TAX_FIELDS} } errors { code message } }
  }
`;

type CodeChanged = { order: Order | null; errors: UserError[] };
// giftCard: the code was a gift card's, not a discount's.
export type ApplyCodeData = { applyCode: CodeChanged & { giftCard: boolean } };
export type ApplyCodeVariables = { input: { orderId: string; code: string } };
export type RemoveCodeData = { removeCode: CodeChanged };
export type RemoveCodeVariables = { input: { orderId: string } };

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
