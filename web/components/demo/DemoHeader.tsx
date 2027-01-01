import Link from "next/link";
import { Lockup } from "@/components/shell/Logo";
import { Button } from "@/components/ui/button";

// Header of the pages that belong to the demo.
export function DemoHeader({ way = true, wide = false }: { /** Show the way back to the front door. */ way?: boolean; /** As wide as the page under it. */ wide?: boolean | "map" }) {
  return (
    <header className={`mx-auto flex h-18 w-full items-center justify-between gap-4 px-5 ${wide === "map" ? "max-w-[84rem]" : wide ? "max-w-7xl" : "max-w-6xl"}`}>
      <Link href="/" className="flex h-11 items-center">
        <span className="sr-only">jwallet home</span>
        <Lockup className="text-(--logo) text-[1.4rem]" />
      </Link>
      <nav aria-label="Main" className="flex items-center gap-1 text-[0.95rem]">
        <Link href="/docs" className="text-muted-foreground hover:text-foreground flex h-11 items-center rounded-full px-3">
          Docs
        </Link>
        {way && (
          <Button asChild variant="outline">
            <Link href="/demo">All demos</Link>
          </Button>
        )}
      </nav>
    </header>
  );
}
