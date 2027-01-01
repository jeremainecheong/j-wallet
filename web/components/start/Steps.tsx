"use client";

import Link from "next/link";
import { useSelectedLayoutSegment } from "next/navigation";
import { LogoSymbol } from "@/components/shell/Logo";
import { X } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { ACTS, END, startOf } from "@/lib/demo/path";
import { cn } from "@/lib/utils";

// How far along the visitor is, and the way out.
export function Steps() {
  const here = useSelectedLayoutSegment();
  const at = here === END ? ACTS.length : ACTS.findIndex(({ slug }) => slug === here);
  return (
    <header className="mx-auto flex h-16 w-full max-w-[84rem] items-center justify-between gap-5 px-5 lg:h-20">
      <Link href="/demo" className="shrink-0 rounded-xl">
        <span className="sr-only">Demo home</span>
        <LogoSymbol className="text-(--logo) size-9" />
      </Link>
      <nav aria-label="Steps" className="w-full max-w-md">
        <ol className="flex gap-1.5">
          {ACTS.map(({ slug, name }, i) => (
            <li key={slug} className="flex-1">
              <Link href={startOf(slug)} aria-current={i === at ? "step" : undefined} className="group focus-visible:ring-ring/60 flex h-9 items-center rounded-md outline-none focus-visible:ring-[3px]">
                <span className="sr-only">
                  {i + 1}. {name}
                </span>
                <span aria-hidden className={cn("h-1 w-full rounded-full transition-colors duration-500", i < at ? "bg-primary" : i === at ? "bg-primary/50" : "bg-border group-hover:bg-input")} />
              </Link>
            </li>
          ))}
        </ol>
      </nav>
      <Button asChild variant="outline" size="icon">
        <Link href="/demo" aria-label="Leave">
          <X />
        </Link>
      </Button>
    </header>
  );
}
