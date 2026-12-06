import Link from "next/link";
import { cn } from "@/lib/utils";

// The jwallet mark: a heavy white j on flat deep green, its square dot gold, echoing Geist's j in the wordmark. Flat colours only.
export function LogoMark({ className }: { className?: string }) {
  return (
    <svg viewBox="0 0 64 64" aria-hidden className={cn("size-7 shrink-0", className)}>
      <rect width="64" height="64" rx="15" fill="#0b3d2e" />
      <path d="M38 27V41a9.5 9.5 0 0 1-19 0" fill="none" stroke="#fff" strokeWidth="9.5" strokeLinecap="round" />
      <rect x="33.25" y="10.5" width="9.5" height="9.5" rx="2" fill="#f2b632" />
    </svg>
  );
}

// The wordmark: the j's dot is gold, like the mark's.
export function Wordmark({ className }: { className?: string }) {
  return (
    <span className={cn("text-[1.1rem] font-bold tracking-[-0.045em]", className)} aria-hidden>
      {/* One glyph, two colours: the top 30% of the j (its square dot) is gold. */}
      <span className="inline-block bg-[linear-gradient(#f2b632_0_30%,var(--foreground)_30%)] bg-clip-text leading-none text-transparent">
        j
      </span>
      wallet
    </span>
  );
}

export function Logo({ className, href = "/", suffix }: { className?: string; href?: string; suffix?: string }) {
  return (
    <Link href={href} className={cn("flex items-center gap-2", className)} aria-label="jwallet home">
      <LogoMark />
      <Wordmark />
      {suffix && <span className="text-muted-foreground text-sm font-normal">{suffix}</span>}
    </Link>
  );
}
