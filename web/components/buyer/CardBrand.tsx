import { cn } from "@/lib/utils";

// A small card-shaped mark for a saved card's brand, in our own metals. Text, not logos: brand artwork and brand
// colours belong to the networks.
const BRANDS: Record<string, { label: string; className: string }> = {
  visa: { label: "VISA", className: "bg-neutral-900 text-white italic tracking-tight" },
  mastercard: { label: "MC", className: "bg-gradient-to-br from-neutral-200 to-neutral-400 text-neutral-900" },
  amex: { label: "AMEX", className: "bg-gradient-to-br from-neutral-500 to-neutral-700 text-white" },
  discover: { label: "DISC", className: "bg-white text-neutral-900" },
};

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
  const known = BRANDS[brand] ?? { label: brand.slice(0, 4).toUpperCase(), className: "bg-muted text-foreground" };
  return (
    <span
      aria-hidden
      className={cn(
        "inline-grid h-7 w-11 shrink-0 place-items-center rounded-[5px] text-[10px] font-bold shadow-sm ring-1 ring-black/10 dark:ring-white/15",
        known.className,
        className,
      )}
    >
      {known.label}
    </span>
  );
}
