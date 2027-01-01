import { cn } from "@/lib/utils";

// Our own card stocks, one for each network, the same large and small. Text, not logos: brand artwork and brand colours
// belong to the networks.
const STOCKS: Record<string, { label: string; card: string; ink: string }> = {
  visa: { label: "VISA", card: "linear-gradient(135deg, #8a2149, #4c0a22 62%, #5f0c27)", ink: "#ffe3ea" },
  mastercard: { label: "MC", card: "linear-gradient(135deg, #ffd3de, #f59db4 60%, #f0889f)", ink: "#3a0519" },
  amex: { label: "AMEX", card: "linear-gradient(135deg, #3b2a44, #1e1327 65%, #2a1c33)", ink: "#f4e9f6" },
  discover: { label: "DISC", card: "linear-gradient(135deg, #fffaf6, #f1e1dc 70%, #e8d2cd)", ink: "#3a0519" },
};
// Two wide rings of light, out of the corner.
const RINGS = "radial-gradient(circle at 104% 128%, #ffffff17 46%, transparent 46.4%), radial-gradient(circle at 104% 128%, #ffffff12 74%, transparent 74.4%)";
const stock = (brand: string) => STOCKS[brand] ?? { ...STOCKS.discover, label: brand.slice(0, 4).toUpperCase() };

export function cardStock(brand: string): React.CSSProperties {
  const { card, ink } = stock(brand);
  return { background: `${RINGS}, ${card}`, color: ink };
}

export function brandName(brand: string): string {
  const names: Record<string, string> = {
    visa: "Visa",
    mastercard: "Mastercard",
    amex: "American Express",
    discover: "Discover",
  };
  return names[brand] ?? brand.charAt(0).toUpperCase() + brand.slice(1);
}

export function CardBrand({ brand, className }: { brand: string; className?: string }) {
  return (
    <span
      aria-hidden
      className={cn("inline-grid h-7 w-11 shrink-0 place-items-center rounded-[5px] text-[10px] font-bold shadow-sm ring-1 ring-white/20 ring-inset", className)}
      style={cardStock(brand)}
    >
      {stock(brand).label}
    </span>
  );
}
