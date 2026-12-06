import { cn } from "@/lib/utils";

// Merchants get a stable colour from their name, so a shop looks the same everywhere.
const MERCHANT_TINTS = [
  "bg-indigo-500 text-white",
  "bg-rose-500 text-white",
  "bg-teal-500 text-white",
  "bg-orange-500 text-white",
  "bg-fuchsia-500 text-white",
  "bg-cyan-600 text-white",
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
