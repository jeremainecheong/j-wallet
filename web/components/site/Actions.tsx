import Link from "next/link";
import { ArrowRight } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { demoEnabled } from "@/lib/demo/config";
import { cn } from "@/lib/utils";
import { TryDemo } from "./TryDemo";

// The two ways in from a public page, side by side: be the shop, or be its customer. Outside the demo they open real sign-ups.
export function Actions({ dark = false, className }: { dark?: boolean; className?: string }) {
  const first = dark ? "bg-white text-neutral-950 hover:bg-white/90" : "bg-neutral-950 text-white hover:bg-neutral-800";
  const second = dark
    ? "border-white/70 bg-transparent text-white hover:bg-white/10 hover:text-white dark:border-white/70 dark:bg-transparent dark:hover:bg-white/10"
    : "border-neutral-950/80 bg-white/40 text-neutral-950 backdrop-blur hover:bg-white/70 hover:text-neutral-950 dark:border-neutral-950/80 dark:bg-white/40 dark:hover:bg-white/70";
  return (
    <div className={cn("flex flex-wrap gap-3", className)}>
      {demoEnabled ? (
        <>
          <TryDemo role="merchant" size="xl" className={first}>
            Try it as a shop
          </TryDemo>
          <TryDemo role="buyer" size="xl" variant="outline" className={second}>
            Try it as a customer
          </TryDemo>
        </>
      ) : (
        <>
          <Button asChild size="xl" className={first}>
            <Link href="/sign-up">
              Open your shop <ArrowRight />
            </Link>
          </Button>
          <Button asChild size="xl" variant="outline" className={second}>
            <Link href="/wallet">Open a wallet</Link>
          </Button>
        </>
      )}
    </div>
  );
}
