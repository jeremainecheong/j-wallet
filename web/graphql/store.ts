// A shop's online store and the orders placed in it, against edge_api's schema.
import type { Money } from "@/lib/money";
import { TAX_FIELDS, type OrderDiscount, type TaxLine, type UserError } from "./checkout";

const MONEY = `{ amountMinor currency }`;

export type StoreItem = {
  id: string;
  name: string;
  description: string;
  category: string;
  price: Money;
  photoId: string | null;
  stock: number | null;
  options: { id: string; name: string; one: boolean; choices: { id: string; name: string; priceMinor: string; soldOut: boolean }[] }[];
  taxRate: { id: string; name: string; percentPpm: number } | null;
};

// Minutes after midnight, on the shop's clock.
export type OpeningHours = { day: string; opens: number; closes: number };
export type PickupDay = { date: string; times: string[] };

export type StoreFront = {
  slug: string;
  merchantName: string;
  about: string;
  address: string;
  pickupNote: string;
  photoId: string | null;
  timeZone: string;
  hours: OpeningHours[];
  items: StoreItem[];
  taxInclusive: boolean;
  pausedUntil: string | null;
  closesAt: string | null;
  opensAt: string | null;
  soonest: string | null;
  days: PickupDay[];
};

export const STORE_QUERY = `
  query Store($slug: String!) {
    store(slug: $slug) {
      slug merchantName about address pickupNote photoId timeZone taxInclusive pausedUntil closesAt opensAt soonest
      hours { day opens closes }
      days { date times }
      items {
        id name description category photoId stock price ${MONEY}
        options { id name one choices { id name priceMinor soldOut } }
        taxRate { id name percentPpm }
      }
    }
  }
`;
export type StoreData = { store: StoreFront | null };

export type StoreOrderState = "UNPAID" | "PAYING" | "EXPIRED" | "NEW" | "PREPARING" | "READY" | "COLLECTED" | "CANCELLED";

export type StoreOrder = {
  code: string;
  number: string;
  state: StoreOrderState;
  merchantName: string;
  storeSlug: string | null;
  customer: string;
  note: string;
  lines: { name: string; detail: string | null; quantity: number; price: Money }[];
  total: Money;
  discount: OrderDiscount | null;
  refunded: Money;
  taxes: TaxLine[];
  taxAdded: boolean;
  taxNumber: string | null;
  asap: boolean;
  readyBy: string;
  createdAt: string;
  paidAt: string | null;
  startedAt: string | null;
  readyAt: string | null;
  closedAt: string | null;
  cancelledBy: "SHOP" | "CUSTOMER" | null;
  orderId: string;
  address: string;
  pickupNote: string;
  timeZone: string;
};

const STORE_ORDER_FIELDS = `
  code number state merchantName storeSlug customer note asap readyBy createdAt paidAt startedAt readyAt closedAt cancelledBy
  orderId address pickupNote timeZone taxAdded
  lines { name detail quantity price ${MONEY} }
  total ${MONEY} refunded ${MONEY} discount { code amount ${MONEY} }
  ${TAX_FIELDS}
`;

export const STORE_ORDER_QUERY = `query StoreOrder($code: String!) { storeOrder(code: $code) { ${STORE_ORDER_FIELDS} } }`;
export type StoreOrderData = { storeOrder: StoreOrder | null };

export const PLACE_STORE_ORDER_MUTATION = `
  mutation PlaceStoreOrder($input: PlaceStoreOrderInput!) {
    placeStoreOrder(input: $input) { storeOrder { code number orderId } errors { code message } }
  }
`;
export type PlaceStoreOrderInput = {
  slug: string;
  lines: { itemId: string; choices: string[]; quantity: number }[];
  totalMinor: string;
  pickupAt: string | null;
  customer: string;
  note: string;
  email: string;
};
export type PlaceStoreOrderVariables = { input: PlaceStoreOrderInput & { idempotencyKey: string } };
export type PlaceStoreOrderData = { placeStoreOrder: { storeOrder: Pick<StoreOrder, "code" | "number" | "orderId"> | null; errors: UserError[] } };

export const CANCEL_STORE_ORDER_MUTATION = `
  mutation CancelStoreOrder($input: CancelStoreOrderInput!) {
    cancelStoreOrder(input: $input) { storeOrder { ${STORE_ORDER_FIELDS} } errors { code message } }
  }
`;
export type CancelStoreOrderVariables = { input: { code: string; idempotencyKey: string } };
export type CancelStoreOrderData = { cancelStoreOrder: { storeOrder: StoreOrder | null; errors: UserError[] } };
