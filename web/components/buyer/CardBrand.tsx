import { cn } from "@/lib/utils";

// Our own card stocks, one for each network, the same large and small. Text, not logos: brand artwork and brand colours
// belong to the networks.
const STOCKS: Record<string, { label: string; card: string; ink: string }> = {
  visa: { label: "VISA", card: "linear-gradient(135deg, #33497a, #16233c 62%, #1f2e4a)", ink: "#eef3fb" },
  mastercard: { label: "MC", card: "linear-gradient(135deg, #e3eadd, #b4c2ab 60%, #9aa890)", ink: "#17211a" },
  amex: { label: "AMEX", card: "linear-gradient(135deg, #3c423d, #1b1f1c 65%, #262b27)", ink: "#f1f3ef" },
  discover: { label: "DISC", card: "linear-gradient(135deg, #fbfbf9, #ebede8 70%, #dde1da)", ink: "#161a17" },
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
