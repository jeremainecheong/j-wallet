import type { Sale } from "./types";

// "2 × Flat white, Bun" for a list row.
export const linesText = ({ lines }: { lines: { name: string; quantity: number }[] }) => lines.map(({ name, quantity }) => (quantity > 1 ? `${quantity} × ${name}` : name)).join(", ");

export function refundState({ refunded, total }: Pick<Sale, "refunded" | "total">): "refunded" | "part_refunded" | null {
  if (refunded <= 0) return null;
  return refunded >= total ? "refunded" : "part_refunded";
}
