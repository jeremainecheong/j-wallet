import { cn } from "@/lib/utils";

// Merchants get a stable shade from their name, so a shop looks the same everywhere.
const MERCHANT_TINTS = [
  "bg-neutral-900 text-white",
  "bg-neutral-700 text-white",
  "bg-neutral-500 text-white",
  "bg-neutral-200 text-neutral-900",
  "bg-stone-800 text-white",
  "bg-zinc-600 text-white",
];

export function merchantTint(name: string) {
  let hash = 0;
  for (const char of name) hash = (hash * 31 + char.charCodeAt(0)) >>> 0;
  return MERCHANT_TINTS[hash % MERCHANT_TINTS.length];
}

export function MerchantAvatar({ name, className }: { name: string | null | undefined; className?: string }) {
  const label = name || "?";
  return (
    <span
      aria-hidden
      className={cn("grid size-10 shrink-0 place-items-center rounded-full font-semibold", merchantTint(label), className)}
    >
      {label.charAt(0).toUpperCase()}
    </span>
  );
}
