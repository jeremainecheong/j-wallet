import type { Qr } from "@/lib/qr";
import { cn } from "@/lib/utils";

// Black on white in both themes: phones cannot read a light code on a dark ground.
export function QrImage({ qr, label, className }: { qr: Qr; label: string; className?: string }) {
  return (
    <svg
      role="img"
      aria-label={label}
      viewBox={`0 0 ${qr.size} ${qr.size}`}
      shapeRendering="crispEdges"
      className={cn("block aspect-square w-full bg-[#fff] text-[#000]", className)}
    >
      <path fill="currentColor" d={qr.path} />
    </svg>
  );
}
