import Link from "next/link";
import { Lockup } from "@/components/shell/Logo";
import { SandboxBadge } from "@/components/shell/SandboxBadge";
import { Button } from "@/components/ui/button";
import { demoEnabled } from "@/lib/demo/config";
import { cn } from "@/lib/utils";

// Header of the public pages. It stays at the top, and shows its line only once something scrolls under it.
// over: it lies on the picture at the top of the page, and gets its own ground once that scrolls away. "picture" is one
// that fills the window, "band" one behind a page of the usual width.
export function PublicHeader({ over }: { over?: "picture" | "band" }) {
  const link = "hover:text-foreground flex h-11 items-center rounded-full px-3 transition-colors duration-150 max-[22rem]:px-2" + (over ? " text-foreground/80" : " text-muted-foreground");
  return (
    <header style={{ viewTransitionName: "site-header" }} className={cn("sticky top-0 z-40", over ? "header-over -mb-16" : "header-line bg-background/92 backdrop-blur-xl backdrop-saturate-150")}>
      <div className={cn("mx-auto flex h-16 w-full items-center gap-3 px-5 max-[22rem]:gap-1 max-[22rem]:px-4", over === "picture" ? "max-w-none md:px-[6vw] 2xl:px-24" : "max-w-6xl")}>
        <Link href="/" aria-label="jwallet home" className="flex h-11 items-center">
          <Lockup className={cn("text-[1.4rem]", "text-(--logo)")} />
        </Link>
        {!over && <SandboxBadge className="max-md:hidden" />}
        <nav aria-label="Main" className="ml-auto flex items-center gap-1 text-[0.95rem]">
          <Link href="/pricing" className={cn(link, "big-text:hidden")}>
            Pricing
          </Link>
          <Link href="/docs" className={cn(link, "max-sm:hidden")}>
            Docs
          </Link>
          <Link href="/sign-in" className={cn(link, "max-sm:hidden")}>
            Sign in
          </Link>
          <Button asChild className={cn("ml-1 max-[22rem]:ml-0 max-[22rem]:px-3 sm:ml-2", "bg-foreground text-background hover:bg-foreground/85 shadow-none")}>
            <Link href={demoEnabled ? "/demo" : "/sign-up"}>
              <span className="big-text:hidden">{demoEnabled ? "See the demo" : "Open your shop"}</span>
              <span className="hidden big-text:inline">{demoEnabled ? "Demo" : "Sign up"}</span>
            </Link>
          </Button>
        </nav>
      </div>
    </header>
  );
}
