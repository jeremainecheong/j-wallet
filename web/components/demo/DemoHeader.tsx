import Link from "next/link";
import { LogoMark, Wordmark } from "@/components/shell/Logo";
import { Button } from "@/components/ui/button";

// Header of the dark pages that belong to the demo.
export function DemoHeader({ way = true, wide = false }: { /** Show the way back to the front door. */ way?: boolean; /** As wide as the page under it. */ wide?: boolean | "map" }) {
  return (
    <header className={`mx-auto flex h-18 items-center justify-between gap-4 px-5 ${wide === "map" ? "max-w-[84rem]" : wide ? "max-w-7xl" : "max-w-6xl"}`}>
      <Link href="/" className="flex items-center gap-2.5">
        <span className="sr-only">jwallet home</span>
        <LogoMark className="size-9" />
        <Wordmark className="text-[1.3rem] max-[22rem]:hidden" />
      </Link>
      <nav aria-label="Main" className="flex items-center gap-1 text-[0.95rem]">
        <Link href="/docs" className="text-vault-muted hover:text-vault-foreground rounded-full px-3 py-2">
          Docs
        </Link>
        {way && (
          <Button asChild variant="vault">
            <Link href="/demo">All demos</Link>
          </Button>
        )}
      </nav>
    </header>
  );
}
