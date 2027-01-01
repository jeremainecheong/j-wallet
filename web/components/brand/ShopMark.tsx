import { shopLook } from "@/lib/shopLook";
import { MARKS } from "@/lib/shopMarks";
import { cn } from "@/lib/utils";

// A shop's mark on its tile: its own drawing, or its first letter. Decoration, so it always sits next to the name in text.
export function ShopMark({ name, className }: { name: string | null | undefined; className?: string }) {
  const { tile, tileInk, mark } = shopLook(name);
  return (
    <span
      aria-hidden
      className={cn("font-display relative grid size-10 shrink-0 place-items-center overflow-hidden rounded-[28%] leading-none shadow-[inset_0_0_0_1px_#161a171f] [print-color-adjust:exact]", className)}
      style={{ background: tile, color: tileInk }}
    >
      {mark ? (
        // The colour is named, or a menu paints the mark grey like its own icons.
        <svg viewBox="0 0 100 100" className="size-full text-inherit">
          {MARKS[mark].map(({ d, fill = "currentColor", line, ends, corners, put }, i) => (
            <path key={i} d={d} fill={fill} stroke={line ? fill : undefined} strokeWidth={line} strokeLinecap={ends} strokeLinejoin={corners} transform={put && `translate(${put[0]} ${put[1]}) scale(${put[2]})`} />
          ))}
        </svg>
      ) : (
        <span className="text-[1.05em]">{(name?.trim() || "?").charAt(0).toUpperCase()}</span>
      )}
    </span>
  );
}
