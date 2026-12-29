// What a buyer lets shops see and send, against edge_api's schema.
import type { UserError } from "./checkout";

export type ShopConsent = {
  merchantId: string;
  merchantName: string | null;
  asked: boolean;
  canAgree: boolean;
  shared: boolean;
  messages: boolean;
};

const FIELDS = "merchantId merchantName asked canAgree shared messages";

export const SHOP_CONSENT_QUERY = `query ShopConsent($orderId: ID!) { shopConsent(orderId: $orderId) { ${FIELDS} } }`;
export type ShopConsentData = { shopConsent: ShopConsent | null };

export const SHOPS_QUERY = `query Shops { viewer { id shops { ${FIELDS} } } }`;
export type ShopsData = { viewer: { id: string; shops: ShopConsent[] } | null };

export const SET_SHOP_CONSENT_MUTATION = `
  mutation SetShopConsent($input: SetShopConsentInput!) {
    setShopConsent(input: $input) { shop { ${FIELDS} } errors { code message } }
  }
`;
export type SetShopConsentVariables = { input: { orderId?: string; merchantId?: string; shared: boolean; messages: boolean } };
export type SetShopConsentData = { setShopConsent: { shop: ShopConsent | null; errors: UserError[] } };

export const ANSWER_SHOP_MESSAGES_MUTATION = `
  mutation AnswerShopMessages($input: AnswerShopMessagesInput!) {
    answerShopMessages(input: $input) { merchantName messages errors { code message } }
  }
`;
export type AnswerShopMessagesVariables = { input: { code: string; messages: boolean } };
export type AnswerShopMessagesData = { answerShopMessages: { merchantName: string | null; messages: boolean | null; errors: UserError[] } };
