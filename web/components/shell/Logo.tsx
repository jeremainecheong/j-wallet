import Link from "next/link";
import { cn } from "@/lib/utils";

// The jwallet mark: a silver coin dropping into a white pocket with a stitched hem, on a near-black tile. Flat colours only.
export function LogoMark({ className }: { className?: string }) {
  return (
    <svg viewBox="0 0 64 64" aria-hidden className={cn("size-7 shrink-0", className)}>
      <rect x="0.5" y="0.5" width="63" height="63" rx="14.5" fill="#111111" stroke="#ffffff" strokeOpacity="0.16" />
      <circle cx="32" cy="24" r="14" fill="#d4d4d4" />
      <circle cx="32" cy="24" r="9.5" fill="none" stroke="#8f8f8f" strokeWidth="2" />
      <path d="M10 30H54V46A9 9 0 0 1 45 55H19A9 9 0 0 1 10 46Z" fill="#fafafa" />
      <path d="M15.5 35.5H48.5" stroke="#111111" strokeWidth="1.8" strokeDasharray="2.6 2.4" strokeLinecap="round" />
    </svg>
  );
}

// The wordmark: plain bold lowercase in the text colour, so it reads on paper and on the vault.
export function Wordmark({ className }: { className?: string }) {
  return (
    <span className={cn("text-[1.1rem] font-bold tracking-[-0.045em]", className)} aria-hidden>
      jwallet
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
