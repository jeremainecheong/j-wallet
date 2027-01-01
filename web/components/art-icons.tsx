import { cn } from "@/lib/utils";

// Leather objects for big moments: an empty list, a result, a question. One to a page, and never beside a row of text; there
// the small icons from icons.tsx belong. They are photographs without a ground, so they lie on a light page or a dark one.
export type ArtIconName = "bag" | "bank" | "calendar" | "card" | "envelope" | "gift" | "key" | "receipt" | "shield" | "wallet";

export function ArtIcon({ name, className }: { name: ArtIconName; className?: string }) {
  return (
    // Already small, and the same size everywhere, so it is shown as it is.
    // eslint-disable-next-line @next/next/no-img-element
    <img src={`/art/objects/${name}.webp`} alt="" width={560} height={560} decoding="async" data-art-icon={name} className={cn("size-36 shrink-0 select-none md:size-44", className)} />
  );
}
