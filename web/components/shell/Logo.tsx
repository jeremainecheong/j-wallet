import Link from "next/link";
import { cn } from "@/lib/utils";

export function Logo({ className, href = "/", suffix }: { className?: string; href?: string; suffix?: string }) {
  return (
    <Link href={href} className={cn("flex items-center gap-2 font-semibold tracking-tight", className)}>
      <span className="bg-primary text-primary-foreground grid size-7 place-items-center rounded-lg text-sm font-bold">J</span>
      <span>J-Wallet</span>
      {suffix && <span className="text-muted-foreground font-normal">{suffix}</span>}
    </Link>
  );
}
