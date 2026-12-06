// Buyer checkout operations against edge_api's schema
// (ruby/edge_api/app/graphql, dumped to ruby/edge_api/schema.graphql).
import type { Money } from "@/lib/money";

export type OrderStatus = "CREATED" | "APPROVED" | "COMPLETED" | "VOIDED";
export type FundingKind = "WALLET" | "CARD";

export type Order = {
  id: string;
  merchantReference: string | null;
  amount: Money;
  status: OrderStatus;
  intent: "CAPTURE" | "AUTHORIZE";
};

export type FundingOption = {
  kind: FundingKind;
  walletId: string | null;
  available: Money | null;
  enabled: boolean;
  disabledReason: string | null;
};

export type UserError = { code: string; message: string };

export type Payment = { id: string; fundingKind: FundingKind; amount: Money };

const ORDER_FIELDS = `
  id
  merchantReference
  status
  intent
  amount { amountMinor currency }
`;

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
      }
    }
  }
`;

export type CheckoutData = {
  viewer: { id: string } | null;
  checkout: { order: Order; fundingOptions: FundingOption[] } | null;
};

export const APPROVE_ORDER_MUTATION = `
  mutation ApproveOrder($input: ApproveOrderInput!) {
    approveOrder(input: $input) {
      order { ${ORDER_FIELDS} }
      payment { id fundingKind amount { amountMinor currency } }
      errors { code message }
    }
  }
`;

export type ApproveOrderData = {
  approveOrder: { order: Order | null; payment: Payment | null; errors: UserError[] };
};

export type ApproveOrderVariables = {
  input: { orderId: string; fundingKind: FundingKind; idempotencyKey: string };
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
