import { Suspense } from "react";
import { cn } from "@/lib/utils";
import { CommandMenu, type CommandSearch } from "./CommandMenu";
import { Logo } from "./Logo";
import { ConsoleNav, ConsoleNavLinks, type NavItem } from "./ConsoleNav";
import { SandboxBadge } from "./SandboxBadge";
import { ThemeToggle } from "./ThemeToggle";

// The sidebar layout shared by the merchant dashboard and the ops console.
export function ConsoleShell({
  area,
  items,
  footer,
  identity,
  search,
  navy = false,
  band,
  children,
}: {
  area?: string;
  items: NavItem[];
  footer?: React.ReactNode;
  /** Who is signed in, on its own line above the footer. */
  identity?: React.ReactNode;
  /** Where words typed in the quick menu are looked up. */
  search?: CommandSearch;
  /** The panel with the figure a page is about is navy (navy-panels in globals.css). */
  navy?: boolean;
  /** A sage line across the very top, so that nobody takes our own pages for a shop's. */
  band?: string;
  children: React.ReactNode;
}) {
  return (
    <div className={cn("flex min-h-dvh flex-col", band && "[--band:1.5rem]")}>
      {band && <header className="bg-[#8f9d86] px-5 text-xs leading-6 font-semibold text-[#161a17] print:hidden">{band}</header>}
      <div className="flex flex-1 flex-col lg:flex-row">
      <aside className="print:hidden bg-sidebar text-sidebar-foreground border-sidebar-border relative isolate shrink-0 lg:w-64 lg:border-r">
       <div className="flex flex-col lg:sticky lg:top-0 lg:h-[calc(100dvh-var(--dock)-var(--band,0rem))]">
        <div className="flex h-16 items-center gap-2 px-5">
          <Logo suffix={area} className="[&>span:first-child]:text-(--logo)" />
          <div className="ml-auto flex items-center gap-1 lg:hidden [&_button]:text-sidebar-foreground [&_button:hover]:bg-sidebar-accent">
            <CommandMenu items={items} search={search} compact />
            {footer}
            <ThemeToggle />
          </div>
        </div>
        <div className="hidden px-3 pt-2 lg:block">
          <CommandMenu items={items} search={search} />
        </div>
        <Suspense fallback={<ConsoleNavLinks items={items} pathname={null} />}>
          <ConsoleNav items={items} />
        </Suspense>
        {identity && <div className="mt-auto hidden px-5 pb-4 lg:block">{identity}</div>}
        <div className={cn("border-sidebar-border hidden items-center gap-2 border-t p-4 lg:flex", !identity && "mt-auto")}>
          <SandboxBadge />
          <div className="[&_button]:text-sidebar-foreground/80 [&_a]:text-sidebar-foreground/80 [&_button:hover]:text-sidebar-foreground [&_button:hover]:bg-sidebar-accent ml-auto flex items-center gap-1">
            {footer}
            <ThemeToggle />
          </div>
        </div>
       </div>
      </aside>
      <main className={cn("min-w-0 flex-1", navy && "navy-panels")}>
        <div className="mx-auto max-w-6xl space-y-10 px-4 pt-5 pb-10 md:px-10 md:py-12 sideways:pt-6">{children}</div>
      </main>
      </div>
    </div>
  );
}

export function PageHeader({ title, description, actions }: { title: string; description?: React.ReactNode; actions?: React.ReactNode }) {
  return (
    <div className="flex flex-wrap items-end justify-between gap-4">
      <div className="space-y-2">
        <h1 className="font-display text-3xl leading-[0.98] md:text-[2.25rem]">{title}</h1>
        {description && <p className="text-muted-foreground max-w-2xl text-[0.95rem] text-pretty">{description}</p>}
      </div>
      {actions && <div className="flex flex-wrap items-center gap-2">{actions}</div>}
    </div>
  );
}
