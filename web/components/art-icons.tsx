import { cn } from "@/lib/utils";

// Large engraved drawings for big moments: empty states, results and sign-in. Use them at 80 px and up; below that the lines
// close up, so use the matching small icon from icons.tsx. The drawing is a mask, so it takes the text colour.
export type ArtIconName =
  | "bank"
  | "cards"
  | "coin"
  | "cracked"
  | "id"
  | "lost"
  | "mail"
  | "pocket"
  | "receipt"
  | "scale"
  | "shield"
  | "wallet";

export function ArtIcon({ name, className }: { name: ArtIconName; className?: string }) {
  const mask = `url(/art/icons/${name}.svg) center / contain no-repeat`;
  return <span aria-hidden data-art-icon={name} className={cn("block size-24 shrink-0 bg-current", className)} style={{ mask, WebkitMask: mask }} />;
}
