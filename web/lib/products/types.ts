// A shop's product, the same at the till and in its online store. Amounts are in minor units.
export type Choice = { id: string; name: string; price: number; sold_out: boolean };
// one: exactly one choice, the first unless the customer says otherwise. any: none, some or all.
export type Option = { id: string; name: string; kind: "one" | "any"; choices: Choice[] };
export type Product = {
  id: string;
  name: string;
  price: number;
  archived: boolean;
  description: string;
  // The heading it stands under. Empty for none.
  category: string;
  options: Option[];
  // Null when the shop does not count this one.
  stock: number | null;
  online: boolean;
  photo: string | null;
  // The product's own rate, "none", or null for the shop's usual one.
  tax_rate?: string | null;
};
