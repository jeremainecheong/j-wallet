import Link from "next/link";
import { Lockup } from "@/components/shell/Logo";
import { SandboxBadge } from "@/components/shell/SandboxBadge";
import { Button } from "@/components/ui/button";
import { demoEnabled } from "@/lib/demo/config";
import { cn } from "@/lib/utils";

// Header of the public pages. onPhoto: over the home page's photograph, which is light in
// either theme and starts at the top of the page.
export function PublicHeader({ onPhoto = false }: { onPhoto?: boolean }) {
  const link = cn("rounded-full px-3 py-2 max-[22rem]:px-2", onPhoto ? "text-neutral-700 hover:text-neutral-950" : "text-muted-foreground hover:text-foreground");
  return (
    <header className={cn("z-30 mx-auto flex h-18 w-full max-w-6xl items-center gap-3 px-5 max-[22rem]:gap-1 max-[22rem]:px-4", onPhoto ? "absolute inset-x-0 top-0 text-neutral-950" : "relative")}>
      <Link href="/" aria-label="jwallet home">
        <Lockup className="text-[1.4rem]" />
      </Link>
      <SandboxBadge className={cn("max-md:hidden", onPhoto && "text-neutral-700")} />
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
        <Button asChild className={cn("ml-1 max-[22rem]:ml-0 max-[22rem]:px-3 sm:ml-2", onPhoto && "bg-neutral-950 text-white hover:bg-neutral-800")}>
          {demoEnabled ? <Link href="/demo">See the demo</Link> : <Link href="/sign-up">Open your shop</Link>}
        </Button>
      </nav>
    </header>
  );
}
