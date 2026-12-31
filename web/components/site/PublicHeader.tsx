import Link from "next/link";
import { Lockup } from "@/components/shell/Logo";
import { SandboxBadge } from "@/components/shell/SandboxBadge";
import { Button } from "@/components/ui/button";
import { demoEnabled } from "@/lib/demo/config";
import { cn } from "@/lib/utils";

// Header of the public pages. It stays at the top, and shows its line only once something scrolls under it.
export function PublicHeader() {
  const link = "text-muted-foreground hover:text-foreground flex h-11 items-center rounded-full px-3 transition-colors duration-150 max-[22rem]:px-2";
  return (
    <header className="header-line bg-background/92 sticky top-0 z-40 backdrop-blur-xl backdrop-saturate-150">
      <div className="mx-auto flex h-16 w-full max-w-6xl items-center gap-3 px-5 max-[22rem]:gap-1 max-[22rem]:px-4">
        <Link href="/" aria-label="jwallet home" className="flex h-11 items-center">
        <Lockup className="text-[1.4rem]" />
      </Link>
      <SandboxBadge className="max-md:hidden" />
      <nav aria-label="Main" className="ml-auto flex items-center gap-1 text-[0.95rem]">
        <Link href="/pricing" className={link}>
          Pricing
        </Link>
        <Link href="/docs" className={cn(link, "max-sm:hidden")}>
          Docs
        </Link>
        <Link href="/sign-in" className={cn(link, "max-sm:hidden")}>
          Sign in
        </Link>
        <Button asChild className="ml-1 max-[22rem]:ml-0 max-[22rem]:px-3 sm:ml-2">
          {demoEnabled ? <Link href="/demo">See the demo</Link> : <Link href="/sign-up">Open your shop</Link>}
        </Button>
      </nav>
      </div>
    </header>
  );
}
