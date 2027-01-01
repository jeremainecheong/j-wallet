"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { ChevronLeft } from "@/components/icons";
import { Button } from "@/components/ui/button";

type Visited = { entries(): { url: string | null }[]; currentEntry: { index: number } | null };

// Whether the page seen before this one, in this tab, is the one at path. Older browsers do not say.
function cameFrom(path: string): boolean {
  const { navigation } = window as { navigation?: Visited };
  const before = navigation?.currentEntry && navigation.entries()[navigation.currentEntry.index - 1]?.url;
  return before ? new URL(before).pathname === path : false;
}

/** A link from one thing to the list it is in. Whoever came from that list finds it as they left it, with the same search and in the
    same place, and anything new in it. */
export function BackLink({ href, ...link }: { href: string; className?: string; children: React.ReactNode }) {
  const router = useRouter();
  return (
    <Link
      {...link}
      href={href}
      onNavigate={(event) => {
        if (!cameFrom(href)) return;
        event.preventDefault();
        window.addEventListener("popstate", () => router.refresh(), { once: true });
        router.back();
      }}
    />
  );
}

/** The same, as it stands over a page of the dashboard. */
export function BackTo({ href, children }: { href: string; children: string }) {
  return (
    <Button asChild variant="ghost" size="sm" className="-ml-2 w-fit print:hidden">
      <BackLink href={href}>
        <ChevronLeft /> {children}
      </BackLink>
    </Button>
  );
}
