import { cn } from "@/lib/utils";

// A small card-shaped mark for a saved card's brand. Text, not logos: brand
// artwork belongs to the networks.
const BRANDS: Record<string, { label: string; className: string }> = {
  visa: {
    label: "VISA",
    className: "bg-[#1a1f71] text-white italic tracking-tight",
  },
  mastercard: { label: "MC", className: "bg-[#1f1f1f] text-[#f79e1b]" },
  amex: { label: "AMEX", className: "bg-[#2e77bb] text-white" },
  discover: { label: "DISC", className: "bg-[#ff6000] text-white" },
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
  const known = BRANDS[brand] ?? {
    label: brand.slice(0, 4).toUpperCase(),
    className: "bg-muted text-foreground",
  };
  return (
    <span
      aria-hidden
      className={cn(
        "inline-grid h-7 w-11 shrink-0 place-items-center rounded-[5px] text-[10px] font-bold shadow-sm ring-1 ring-black/5",
        known.className,
        className,
      )}
    >
      {known.label}
    </span>
  );
}
