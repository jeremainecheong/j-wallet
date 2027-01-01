import Link from "next/link";
import { cn } from "@/lib/utils";
import { FLAP, WORDMARK } from "./logo-paths";

// The jwallet symbol, "Flap": a wallet as one shape and one curve, in the text colour. Drawn in design/icons/appicon.py.
export function LogoSymbol({ className }: { className?: string }) {
  return (
    <svg viewBox="14 14 36 36" aria-hidden fill="currentColor" className={cn("size-[1.2em] shrink-0", className)}>
      <path d={FLAP} />
    </svg>
  );
}

// The symbol on its sage tile, as it looks on a home screen.
export function LogoMark({ className }: { className?: string }) {
  return (
    <svg viewBox="0 0 64 64" aria-hidden className={cn("size-7 shrink-0", className)}>
      <rect x="0.5" y="0.5" width="63" height="63" rx="14.5" fill="#455d49" stroke="#ffffff" strokeOpacity="0.16" />
      <path d={FLAP} fill="#ffffff" />
    </svg>
  );
}

// The name in our own letters, with the symbol as the dot on its j. It takes the text colour, and its size follows the font size.
// Under the pointer, inside a link, the dot opens and shuts once (app/motion.css, .logo-dot).
const { width, height, d } = WORDMARK;
const [stem, body, lid, ...rest] = d.split(/(?=M)/);

export function Wordmark({ className }: { className?: string }) {
  return (
    <svg
      viewBox={`0 0 ${width} ${height}`}
      aria-hidden
      fill="currentColor"
      className={cn("shrink-0 overflow-visible text-[1.1rem]", className)}
      style={{ width: `${width / 1000}em`, height: `${height / 1000}em` }}
    >
      <path d={stem + rest.join("")} />
      <g className="logo-dot">
        <path d={body} />
        <path d={lid} />
      </g>
    </svg>
  );
}

// The logo as it stands in a line: set the font size to scale it.
export const Lockup = ({ className }: { className?: string }) => (
  <span className={cn("flex items-center text-[1.15rem]", className)}>
    <Wordmark className="text-[1.14em]" />
  </span>
);

export function Logo({ className, href = "/", suffix }: { className?: string; href?: string; suffix?: string }) {
  return (
    <Link href={href} className={cn("flex min-h-11 items-center gap-2", className)}>
      <Lockup />
      <span className="sr-only">jwallet </span>
      {suffix && <span className="text-sm font-normal opacity-70 big-text:sr-only">{suffix}</span>}
      <span className="sr-only"> home</span>
    </Link>
  );
}
