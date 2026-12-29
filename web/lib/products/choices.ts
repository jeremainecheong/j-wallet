// What a customer may choose, and what it then costs. Free of React so the till, the store and the tests share it.
import type { Option, Product } from "./types";

type Priced = Pick<Product, "price" | "options">;

// Below this many, say how many are left.
export const FEW = 5;

const available = (option: Option) => option.choices.filter((choice) => !choice.sold_out);

// Something on every "one" option, so most people can add it as it is.
export const startingChoices = ({ options }: Priced): string[] => options.flatMap((option) => (option.kind === "one" ? available(option).slice(0, 1).map(({ id }) => id) : []));

export function choose(option: Option, chosen: string[], id: string): string[] {
  if (option.kind === "any") return chosen.includes(id) ? chosen.filter((other) => other !== id) : [...chosen, id];
  const others = new Set(option.choices.map((choice) => choice.id));
  return [...chosen.filter((other) => !others.has(other)), id];
}

const picked = ({ options }: Pick<Product, "options">, chosen: string[]) => options.flatMap((option) => option.choices.filter(({ id }) => chosen.includes(id)));

export const priceWith = (product: Priced, chosen: string[]) => picked(product, chosen).reduce((sum, choice) => sum + choice.price, product.price);

// "Large, Oat milk", in the shop's own order.
export const detailOf = (product: Pick<Product, "options">, chosen: string[]) =>
  picked(product, chosen)
    .map(({ name }) => name)
    .join(", ");

// Whether it is still sold that way.
export const fits = ({ options }: Pick<Product, "options">, chosen: string[]) =>
  chosen.every((id) => options.some((option) => available(option).some((choice) => choice.id === id))) &&
  options.every((option) => option.kind === "any" || option.choices.filter(({ id }) => chosen.includes(id)).length === 1);

// Nothing left of it, or of something every customer has to choose.
export const soldOut = ({ stock, options }: Pick<Product, "stock" | "options">) =>
  stock === 0 || options.some((option) => option.kind === "one" && available(option).length === 0);

export const fewLeft = ({ stock }: Pick<Product, "stock">) => stock !== null && stock > 0 && stock <= FEW;

// The same product chosen the same way is one line, in whatever order it was tapped.
export const lineKey = (id: string, chosen: string[]) => [id, ...[...chosen].sort()].join("+");

// Headings in the order the shop first used them; products without one come first.
export function sections<T extends Pick<Product, "category">>(products: T[]): { name: string; products: T[] }[] {
  const byName = new Map<string, T[]>([["", []]]);
  for (const product of products) byName.set(product.category, [...(byName.get(product.category) ?? []), product]);
  return [...byName].map(([name, own]) => ({ name, products: own })).filter((section) => section.products.length > 0);
}
