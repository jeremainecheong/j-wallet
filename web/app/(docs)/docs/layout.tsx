import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { DocsLinks, DocsMenu, DocsNav } from "@/components/docs/DocsNav";
import { DocsSearch } from "@/components/docs/DocsSearch";
import { Logo } from "@/components/shell/Logo";
import { ThemeToggle } from "@/components/shell/ThemeToggle";
import { Button } from "@/components/ui/button";
import { searchIndex, sections } from "@/lib/docs/nav";

export const metadata: Metadata = {
  title: { template: "%s · jwallet docs", default: "Docs · jwallet" },
  description: "Take payments with jwallet: quickstart, webhooks, client libraries and the full API reference.",
};

export default function DocsLayout({ children }: { children: React.ReactNode }) {
  return (
    <div className="min-h-dvh">
      <a
        href="#content"
        className="bg-primary text-primary-foreground sr-only z-50 rounded-full px-4 py-2 text-sm font-medium focus:not-sr-only focus:fixed focus:top-3 focus:left-3"
      >
        Skip to content
      </a>
      <div className="bg-background/85 sticky top-0 z-40 backdrop-blur-xl">
        <header className="mx-auto flex h-16 max-w-[90rem] items-center gap-3 px-4 md:px-8">
          <Logo suffix="Docs" />
          <div className="ml-auto flex items-center gap-1.5">
            <DocsSearch entries={searchIndex} />
            <Button asChild variant="ghost" className="max-sm:hidden">
              <Link href="/dashboard">Dashboard</Link>
            </Button>
            <ThemeToggle />
          </div>
        </header>
        <Suspense fallback={<div className="h-12 border-b md:hidden" />}>
          <DocsMenu sections={sections} className="md:hidden" />
        </Suspense>
      </div>
      <div className="mx-auto flex max-w-[90rem] md:px-5">
        <aside className="sticky top-16 hidden h-[calc(100dvh-4rem)] w-60 shrink-0 overflow-y-auto pt-8 pb-12 md:block">
          <Suspense fallback={<DocsLinks sections={sections} pathname={null} />}>
            <DocsNav sections={sections} />
          </Suspense>
        </aside>
        <main id="content" className="min-w-0 flex-1 px-4 pt-10 pb-28 md:px-10 md:pt-12 lg:px-14">
          {children}
        </main>
      </div>
    </div>
  );
}
