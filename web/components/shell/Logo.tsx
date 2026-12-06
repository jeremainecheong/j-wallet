import Link from "next/link";
import { cn } from "@/lib/utils";

// The J-Wallet mark: a lowercase j whose dot is a coin, on the brand gradient.
export function LogoMark({ className }: { className?: string }) {
  // Identical definitions everywhere, so repeated ids on one page are harmless.
  const id = "jw-logo";
  return (
    <svg viewBox="0 0 32 32" aria-hidden className={cn("size-7 shrink-0", className)}>
      <defs>
        <linearGradient id={`${id}-bg`} x1="0" y1="0" x2="1" y2="1">
          <stop offset="0" stopColor="#4338ca" />
          <stop offset="0.55" stopColor="#6d4aff" />
          <stop offset="1" stopColor="#a855f7" />
        </linearGradient>
        <radialGradient id={`${id}-glow`} cx="0.85" cy="0.1" r="0.7">
          <stop offset="0" stopColor="#67e8f9" stopOpacity="0.75" />
          <stop offset="1" stopColor="#67e8f9" stopOpacity="0" />
        </radialGradient>
      </defs>
      <rect width="32" height="32" rx="9" fill={`url(#${id}-bg)`} />
      <rect width="32" height="32" rx="9" fill={`url(#${id}-glow)`} />
      <path d="M20.5 14v5.5a5 5 0 0 1-10 0" fill="none" stroke="#fff" strokeWidth="3.4" strokeLinecap="round" />
      <circle cx="20.5" cy="8.4" r="3.2" fill="#fde68a" />
      <circle cx="20.5" cy="8.4" r="1.7" fill="none" stroke="#f59e0b" strokeWidth="0.9" />
    </svg>
  );
}

export function Logo({ className, href = "/", suffix }: { className?: string; href?: string; suffix?: string }) {
  return (
    <Link href={href} className={cn("flex items-center gap-2", className)} aria-label="J-Wallet home">
      <LogoMark />
      <span className="text-[1.05rem] font-semibold tracking-tight">
        j<span className="text-primary">wallet</span>
      </span>
      {suffix && <span className="text-muted-foreground text-sm font-normal">{suffix}</span>}
    </Link>
  );
}
