// What a customer is about to order. The lines and limits are the till's (lib/till/cart); this adds what a store needs.
import type { PlaceStoreOrderInput, StoreFront, StoreItem } from "@/graphql/store";
import { UNTAXED, type TaxSettings } from "@/lib/tax";
import { addItem, priced, quantityOf, type Cart } from "@/lib/till/cart";
import type { Product } from "@/lib/products/types";

const toProduct = ({ price, photoId, options, taxRate, ...item }: StoreItem): Product => ({
  ...item,
  price: Number(price.amountMinor),
  photo: photoId,
  archived: false,
  online: true,
  tax_rate: taxRate?.id ?? UNTAXED,
  options: options.map(({ one, choices, ...option }) => ({
    ...option,
    kind: one ? "one" : "any",
    choices: choices.map(({ priceMinor, soldOut, ...choice }) => ({ ...choice, price: Number(priceMinor), sold_out: soldOut })),
  })),
});

// The store's items the way the rest of the shop's pages read them, and the tax they are sold under.
export function shelf({ items, taxInclusive }: Pick<StoreFront, "items" | "taxInclusive">): { products: Product[]; tax: TaxSettings; currency: string } {
  const rates = new Map(items.flatMap(({ taxRate }) => (taxRate ? [[taxRate.id, { id: taxRate.id, name: taxRate.name, percent_ppm: taxRate.percentPpm }] as const] : [])));
  return {
    products: items.map(toProduct),
    tax: { rates: [...rates.values()], default_rate: null, inclusive: taxInclusive, number: "" },
    currency: items[0]?.price.currency ?? "USD",
  };
}

export const MAX_OF_ONE = 20;

// How many more of it can go in the basket.
export const roomFor = (product: Pick<Product, "id" | "stock">, cart: Cart) => Math.max(Math.min(product.stock ?? MAX_OF_ONE, MAX_OF_ONE) - quantityOf(cart, product.id), 0);

export function addMany(cart: Cart, product: Product, choices: string[], quantity: number): Cart {
  let next = cart;
  for (let i = 0; i < quantity; i++) next = addItem(next, product, choices);
  return next;
}

export const orderLines = (cart: Cart): PlaceStoreOrderInput["lines"] => cart.map(({ item, choices, quantity }) => ({ itemId: item!, choices: choices ?? [], quantity }));

// The total, and the tax that comes on top of the prices.
export function due(cart: Cart, tax: TaxSettings) {
  const { total, taxes } = priced(cart, tax);
  return { total, added: tax.inclusive ? [] : taxes.filter(({ amount }) => amount > 0) };
}

// An order placed from this browser, to find the way back to it.
export type Placed = { code: string; slug: string; number: string; at: number; paid?: boolean; over?: boolean };
const KEPT = 8;
const FRESH_MS = 20 * 60 * 60 * 1000;

export function readPlaced(text: string | null): Placed[] {
  try {
    const saved = JSON.parse(text ?? "") as Placed[];
    return Array.isArray(saved) ? saved.filter((one) => typeof one?.code === "string" && typeof one.at === "number") : [];
  } catch {
    return [];
  }
}
export const withPlaced = (all: Placed[], one: Placed) => [one, ...all.filter(({ code }) => code !== one.code)].slice(0, KEPT);
// The one to offer on the shop's page: recent and not over yet.
export const underWay = (all: Placed[], slug: string, now: number) => all.find((one) => one.slug === slug && !one.over && now - one.at < FRESH_MS) ?? null;
