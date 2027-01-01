import { shopLook, type Mark } from "@/lib/shopLook";
import { cn } from "@/lib/utils";

const LEAF =
  "M50 96C50 60 50 36 50 6M50 78C34 76 22 64 18 46C36 46 48 58 50 78ZM50 78C66 76 78 64 82 46C64 46 52 58 50 78ZM50 50C38 48 28 38 26 22C40 24 49 34 50 50ZM50 50C62 48 72 38 74 22C60 24 51 34 50 50Z";

// Each fills the whole tile, in the 100 by 100 of its drawing.
const MARKS: Record<Mark, React.ReactNode> = {
  leaf: <path transform="translate(13 12) scale(.74)" d={LEAF} fill="currentColor" stroke="currentColor" strokeWidth="5" strokeLinecap="round" />,
  pole: [-40, 0, 40, 80, 120].map((x) => (
    <g key={x}>
      <path d={`M${x} 110L${x + 62} -10h18L${x + 18} 110Z`} fill="#b5322c" />
      <path d={`M${x + 20} 110L${x + 82} -10h14L${x + 34} 110Z`} fill="#27405a" />
    </g>
  )),
  books: (
    <>
      <rect x="12" y="20" width="17" height="66" rx="4" fill="#a8492b" />
      <rect x="32" y="32" width="15" height="54" rx="4" fill="#27405a" />
      <rect x="50" y="14" width="18" height="72" rx="4" fill="#d9a441" />
      <rect x="71" y="26" width="16" height="60" rx="4" fill="#1b2a3a" />
    </>
  ),
  pine: (
    <g fill="currentColor">
      <path d="M50 14L73 54H27Z" strokeLinejoin="round" stroke="currentColor" strokeWidth="6" />
      <circle cx="50" cy="77" r="11" />
    </g>
  ),
  vase: <path d="M39 16H61V28C61 38 78 46 78 62C78 78 66 86 50 86C34 86 22 78 22 62C22 46 39 38 39 28Z" fill="currentColor" stroke="currentColor" strokeWidth="5" strokeLinejoin="round" />,
};

// A shop's mark on its tile: its own drawing, or its first letter. Decoration, so it always sits next to the name in text.
export function ShopMark({ name, className }: { name: string | null | undefined; className?: string }) {
  const { tile, tileInk, mark } = shopLook(name);
  return (
    <span
      aria-hidden
      className={cn("font-display relative grid size-10 shrink-0 place-items-center overflow-hidden rounded-[28%] leading-none shadow-[inset_0_0_0_1px_#161a171f]", className)}
      style={{ background: tile, color: tileInk }}
    >
      {mark ? (
        <svg viewBox="0 0 100 100" className="size-full">
          {MARKS[mark]}
        </svg>
      ) : (
        <span className="text-[1.05em]">{(name?.trim() || "?").charAt(0).toUpperCase()}</span>
      )}
    </span>
  );
}
