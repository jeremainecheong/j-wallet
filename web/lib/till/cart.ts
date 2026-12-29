// What is being rung up. Kept free of React so it can be tested on its own.
import { quote, rateFor, type TaxSettings } from "@/lib/tax";
import type { Sale, TillItem } from "./types";

// item is the shop's item, or missing for an amount typed by hand.
export type CartLine = { key: string; item?: string; name: string; price: number; quantity: number; tax_rate?: string | null };
export type Cart = CartLine[];

export const MAX_QUANTITY = 99;
export const MAX_LINES = 60;
// In minor units, the same for one line and for the whole sale.
// Less than this cannot be charged to a card.
export const MIN_TOTAL = 50;
export const MAX_TOTAL = 1_000_000;
export const CUSTOM = "Counter sale";

// What the lines cost at the shop's prices.
export const total = (cart: Cart) => cart.reduce((sum, line) => sum + line.price * line.quantity, 0);
// What the customer owes for them, and the tax in it.
export const priced = (cart: Cart, tax: TaxSettings) =>
  quote(
    cart.map((line) => ({ amount: line.price * line.quantity, rate: rateFor(tax, line.tax_rate) })),
    tax.inclusive,
  );
export const count = (cart: Cart) => cart.reduce((sum, line) => sum + line.quantity, 0);
export const quantityOf = (cart: Cart, item: string) => cart.find((line) => line.item === item)?.quantity ?? 0;

// The cart as it was when the change would break a limit.
const within = (next: Cart, before: Cart) =>
  next.length > MAX_LINES || total(next) > MAX_TOTAL || next.some((line) => line.quantity > MAX_QUANTITY) ? before : next;

export function addItem(cart: Cart, { id, name, price, tax_rate }: TillItem): Cart {
  const found = cart.some((line) => line.item === id);
  const next = found
    ? cart.map((line) => (line.item === id ? { ...line, quantity: line.quantity + 1 } : line))
    : [...cart, { key: id, item: id, name, price, tax_rate, quantity: 1 }];
  return within(next, cart);
}

export function addAmount(cart: Cart, price: number, name: string, key: string): Cart {
  if (price <= 0) return cart;
  return within([...cart, { key, name: name.trim() || CUSTOM, price, quantity: 1 }], cart);
}

export function changeQuantity(cart: Cart, key: string, by: number): Cart {
  const next = cart.map((line) => (line.key === key ? { ...line, quantity: line.quantity + by } : line)).filter((line) => line.quantity > 0);
  return within(next, cart);
}

// After the shop's items changed: today's names and prices, without what is no longer sold.
export function reprice(cart: Cart, items: TillItem[]): Cart {
  return cart.flatMap((line) => {
    if (!line.item) return [line];
    const now = items.find((item) => item.id === line.item);
    return now ? [{ ...line, name: now.name, price: now.price, tax_rate: now.tax_rate }] : [];
  });
}

// amount is the total the customer was told.
export const saleRequest = (cart: Cart, tax: TaxSettings) => ({
  amount: priced(cart, tax).total,
  lines: cart.map(({ item, name, price, quantity }) => (item ? { item, quantity } : { name, price, quantity })),
});

// Digits are typed from the right, as on any till: 4, 5, 0 reads 4.50.
export function pressKey(minor: number, key: string): number {
  if (key === "back") return Math.floor(minor / 10);
  const next = Number(`${minor}${key}`);
  return next > MAX_TOTAL ? minor : next;
}

// What survives a reload: a till that restarts in the middle of a sale must not lose it, or it would be rung up twice.
export type Saved = { cart: Cart; sale: Sale | null };

export function readSaved(text: string | null): Saved {
  try {
    const saved = JSON.parse(text ?? "") as Saved;
    if (Array.isArray(saved.cart)) return { cart: saved.cart, sale: saved.sale ?? null };
  } catch {
    // Nothing saved, or not by us.
  }
  return { cart: [], sale: null };
}
