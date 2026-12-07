import Link from "next/link";
import { cn } from "@/lib/utils";

// The jwallet mark: a heavy white j on flat near-black, its square dot silver, echoing Geist's j in the wordmark. Flat colours only.
export function LogoMark({ className }: { className?: string }) {
  return (
    <svg viewBox="0 0 64 64" aria-hidden className={cn("size-7 shrink-0", className)}>
      <rect x="0.5" y="0.5" width="63" height="63" rx="14.5" fill="#111111" stroke="#ffffff" strokeOpacity="0.16" />
      <path d="M38 27V41a9.5 9.5 0 0 1-19 0" fill="none" stroke="#fff" strokeWidth="9.5" strokeLinecap="round" />
      <rect x="33.25" y="10.5" width="9.5" height="9.5" rx="2" fill="#a3a3a3" />
    </svg>
  );
}

// The wordmark: the j's dot is silver, like the mark's. The rest takes the text colour, so it reads on paper and on the vault.
export function Wordmark({ className }: { className?: string }) {
  return (
    <span className={cn("text-[1.1rem] font-bold tracking-[-0.045em]", className)} aria-hidden>
      {/* One glyph, two colours: a silver copy of the j, clipped to its top 30% (the square dot), sits over it. */}
      <span className="relative inline-block leading-none">
        j
        <span className="absolute inset-0 text-[#a3a3a3] [clip-path:inset(0_0_70%_0)]">j</span>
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
      {suffix && <span className="text-sm font-normal opacity-60">{suffix}</span>}
    </Link>
  );
}
