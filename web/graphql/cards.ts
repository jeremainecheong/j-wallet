// Saved cards (edge_api savePaymentMethod / setDefaultPaymentMethod /
// removePaymentMethod, Buyer.paymentMethods).
import type { UserError } from "./auth";

export type SavedCard = {
  id: string;
  brand: string;
  last4: string;
  expMonth: number;
  expYear: number;
  isDefault: boolean;
};

const CARD_FIELDS = "id brand last4 expMonth expYear isDefault";

export const SAVED_CARDS_QUERY = `
  query SavedCards {
    viewer { id email paymentMethods { ${CARD_FIELDS} } }
  }
`;

export type SavedCardsData = {
  viewer: {
    id: string;
    email: string | null;
    paymentMethods: SavedCard[];
  } | null;
};

export const SAVE_CARD_MUTATION = `
  mutation SavePaymentMethod($input: SavePaymentMethodInput!) {
    savePaymentMethod(input: $input) {
      paymentMethod { ${CARD_FIELDS} }
      errors { code message }
    }
  }
`;

export type SaveCardData = {
  savePaymentMethod: { paymentMethod: SavedCard | null; errors: UserError[] };
};
export type SaveCardVariables = {
  input: { stripePaymentMethodId: string; idempotencyKey: string };
};

export const SET_DEFAULT_CARD_MUTATION = `
  mutation SetDefaultPaymentMethod($input: SetDefaultPaymentMethodInput!) {
    setDefaultPaymentMethod(input: $input) {
      paymentMethods { ${CARD_FIELDS} }
      errors { code message }
    }
  }
`;

export const REMOVE_CARD_MUTATION = `
  mutation RemovePaymentMethod($input: RemovePaymentMethodInput!) {
    removePaymentMethod(input: $input) {
      paymentMethods { ${CARD_FIELDS} }
      errors { code message }
    }
  }
`;

export type SetDefaultCardData = {
  setDefaultPaymentMethod: { paymentMethods: SavedCard[]; errors: UserError[] };
};
export type RemoveCardData = {
  removePaymentMethod: { paymentMethods: SavedCard[]; errors: UserError[] };
};
export type CardRefVariables = { input: { id: string } };

export function expiry(card: SavedCard): string {
  return `${String(card.expMonth).padStart(2, "0")}/${String(card.expYear).slice(-2)}`;
}
