// What renews by itself: joining a shop's plan and running it from the buyer's side, against edge_api's schema.
import type { Money } from "@/lib/money";
import { ATTEMPT_FIELDS, type PaymentAttempt, type UserError } from "./checkout";

export type Plan = {
  id: string;
  code: string;
  name: string;
  description: string | null;
  // For one period, which is periodCount units long.
  price: Money;
  periodUnit: "WEEK" | "MONTH" | "YEAR";
  periodCount: number;
  trialDays: number;
  // What people get to use at the counter, such as "coffee"; null for nothing.
  includes: string | null;
  includesCount: number;
  includesEvery: "DAY" | "PERIOD" | null;
};

// What joining now would mean for whoever asks. Each buyer gets a shop's free days once.
export type Offer = {
  plan: Plan;
  merchantName: string;
  joinable: boolean;
  trial: boolean;
  dueToday: Money;
  firstChargeAt: string;
  // The first charge after today.
  nextChargeAt: string;
  // The one the signed-in buyer already has.
  subscriptionId: string | null;
};

export type PayWith = "WALLET" | "CARD";

export type Subscription = {
  id: string;
  plan: Plan;
  merchantName: string;
  status: "JOINING" | "TRIALING" | "ACTIVE" | "PAST_DUE" | "PAUSED" | "CANCELED";
  payWith: PayWith;
  // The card that pays, or that steps in when the balance is too low.
  cardId: string | null;
  // Ends or pauses at periodEnd.
  ends: boolean;
  pauses: boolean;
  stoppedBy: "BUYER" | "SHOP" | "JWALLET" | null;
  cancelReason: string | null;
  failureCode: string | null;
  paymentUnderWay: boolean;
  // What is paid for, or free, runs until then.
  periodEnd: string;
  createdAt: string;
  resumesAt: string | null;
  canceledAt: string | null;
  nextTryAt: string | null;
  retryUntil: string | null;
  // Of what the plan includes, for now.
  usesLeft: number;
  moreAt: string | null;
  // Begins at periodEnd.
  nextPlan: Plan | null;
};

// Another plan of the shop this can become.
export type SubscriptionSwitch = {
  plan: Plan;
  // Null when what is paid for is worth more than this plan. credit is already out of dueToday.
  now: { dueToday: Money; credit: Money; nextChargeAt: string } | null;
  // Begins then for somebody who first uses up what they paid for.
  laterAt: string;
};

// One of them, handed over. The shop's till shows the same number.
export type SubscriptionUse = { id: string; number: string; usedAt: string; undone: boolean };

export type SubscriptionPayment = {
  id: string;
  orderId: string;
  amount: Money;
  // Taken off for what was not used of the plan before.
  credit: Money;
  planName: string | null;
  paid: boolean;
  at: string;
  periodStart: string;
  periodEnd: string;
};

const MONEY = "{ amountMinor currency }";
const PLAN_FIELDS = `id code name description periodUnit periodCount trialDays includes includesCount includesEvery price ${MONEY}`;
const SUBSCRIPTION_FIELDS = `
  id merchantName status payWith cardId ends pauses stoppedBy cancelReason failureCode paymentUnderWay
  periodEnd createdAt resumesAt canceledAt nextTryAt retryUntil usesLeft moreAt plan { ${PLAN_FIELDS} } nextPlan { ${PLAN_FIELDS} }
`;
const USE_FIELDS = "id number usedAt undone";
const BUYER_FIELDS = `viewer { id email wallet(currency: $currency) { available ${MONEY} } }`;

export type SubscriptionBuyer = { id: string; email: string | null; wallet: { available: Money } };

// Readable before sign-in. Signed in, it says what joining means for this buyer.
export const SUBSCRIPTION_OFFER_QUERY = `
  query SubscriptionOffer($code: String!, $currency: String!) {
    subscriptionOffer(code: $code) {
      merchantName joinable trial firstChargeAt nextChargeAt subscriptionId dueToday ${MONEY} plan { ${PLAN_FIELDS} }
    }
    ${BUYER_FIELDS}
  }
`;
export type SubscriptionOfferData = { subscriptionOffer: Offer | null; viewer: SubscriptionBuyer | null };

export const SUBSCRIPTIONS_QUERY = `
  query Subscriptions { viewer { id subscriptions { ${SUBSCRIPTION_FIELDS} } } }
`;
export type SubscriptionsData = { viewer: { id: string; subscriptions: Subscription[] } | null };

export const SUBSCRIPTION_QUERY = `
  query Subscription($id: ID!, $currency: String!) {
    subscription(id: $id) {
      subscription { ${SUBSCRIPTION_FIELDS} }
      uses { ${USE_FIELDS} }
      payments { id orderId planName paid at periodStart periodEnd amount ${MONEY} credit ${MONEY} }
      switches { plan { ${PLAN_FIELDS} } laterAt now { nextChargeAt dueToday ${MONEY} credit ${MONEY} } }
      paymentAttempt { ${ATTEMPT_FIELDS} }
    }
    ${BUYER_FIELDS}
  }
`;
export type SubscriptionDetails = { subscription: Subscription; payments: SubscriptionPayment[]; uses: SubscriptionUse[]; switches: SubscriptionSwitch[]; paymentAttempt: PaymentAttempt | null };
export type SubscriptionData = { subscription: SubscriptionDetails | null; viewer: SubscriptionBuyer | null };

const paying = (name: string, input: string) => `
  mutation ${name[0].toUpperCase()}${name.slice(1)}($input: ${input}!) {
    ${name}(input: $input) { subscription { ${SUBSCRIPTION_FIELDS} } paymentAttempt { ${ATTEMPT_FIELDS} } errors { code message } }
  }
`;
const changing = (name: string, input: string) => `
  mutation ${name[0].toUpperCase()}${name.slice(1)}($input: ${input}!) {
    ${name}(input: $input) { subscription { ${SUBSCRIPTION_FIELDS} } errors { code message } }
  }
`;

export type SubscriptionAnswer = { subscription: Subscription | null; paymentAttempt?: PaymentAttempt | null; errors: UserError[] };
export type HowToPay = { payWith: PayWith; savedPaymentMethodId?: string };

export const START_SUBSCRIPTION_MUTATION = paying("startSubscription", "StartSubscriptionInput");
export type StartSubscriptionInput = HowToPay & { planId: string; dueTodayMinor: string; idempotencyKey: string };

// What is overdue, or the first period after a pause.
export const PAY_SUBSCRIPTION_MUTATION = paying("paySubscription", "PaySubscriptionInput");
export type PaySubscriptionInput = { id: string; amountMinor: string; idempotencyKey: string };

// dueTodayMinor is what the buyer was shown; "0" for PERIOD_END.
export const SWITCH_SUBSCRIPTION_MUTATION = paying("switchSubscription", "SwitchSubscriptionInput");
export type SwitchSubscriptionInput = { id: string; planId: string; when: "NOW" | "PERIOD_END"; dueTodayMinor: string; idempotencyKey: string };

export const CHANGE_SUBSCRIPTION_MUTATION = changing("changeSubscription", "ChangeSubscriptionInput");
export type ChangeSubscriptionInput = { id: string; change: "CANCEL" | "PAUSE" | "KEEP"; months?: number };

export const SET_SUBSCRIPTION_PAYMENT_MUTATION = changing("setSubscriptionPayment", "SetSubscriptionPaymentInput");
export type SetSubscriptionPaymentInput = HowToPay & { id: string };

export const USE_SUBSCRIPTION_MUTATION = `
  mutation UseSubscription($input: UseSubscriptionInput!) {
    useSubscription(input: $input) { subscription { ${SUBSCRIPTION_FIELDS} } use { ${USE_FIELDS} } errors { code message } }
  }
`;
export type UseSubscriptionInput = { id: string; idempotencyKey: string };
export type UseSubscriptionAnswer = { subscription: Subscription | null; use: SubscriptionUse | null; errors: UserError[] };

// Gives up on a payment the bank is asking about.
export const STOP_SUBSCRIPTION_PAYMENT_MUTATION = changing("stopSubscriptionPayment", "StopSubscriptionPaymentInput");
