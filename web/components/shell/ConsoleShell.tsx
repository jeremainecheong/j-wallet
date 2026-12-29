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
  children,
}: {
  area: string;
  items: NavItem[];
  footer?: React.ReactNode;
  /** Who is signed in, on its own line above the footer. */
  identity?: React.ReactNode;
  /** Where words typed in the quick menu are looked up. */
  search?: CommandSearch;
  children: React.ReactNode;
}) {
  return (
    <div className="flex min-h-dvh flex-col md:flex-row">
      <aside className="print:hidden bg-vault text-sidebar-foreground relative isolate flex shrink-0 flex-col md:sticky md:top-0 md:h-dvh md:w-64">
        <div className="flex h-16 items-center gap-2 px-5">
          <Logo suffix={area} />
          <div className="ml-auto flex items-center gap-1 md:hidden [&_button]:text-sidebar-foreground [&_button:hover]:bg-white/10">
            <CommandMenu items={items} search={search} compact />
            {footer}
            <ThemeToggle />
          </div>
        </div>
        <div className="hidden px-3 pt-2 md:block">
          <CommandMenu items={items} search={search} />
        </div>
        <Suspense fallback={<ConsoleNavLinks items={items} pathname={null} />}>
          <ConsoleNav items={items} />
        </Suspense>
        {identity && <div className="mt-auto hidden px-5 pb-4 md:block">{identity}</div>}
        <div className={cn("border-sidebar-border hidden items-center gap-2 border-t p-4 md:flex", !identity && "mt-auto")}>
          <SandboxBadge />
          <div className="[&_button]:text-sidebar-foreground/80 [&_a]:text-sidebar-foreground/80 [&_button:hover]:text-sidebar-foreground [&_button:hover]:bg-white/10 ml-auto flex items-center gap-1">
            {footer}
            <ThemeToggle />
          </div>
        </div>
      </aside>
      <main className="min-w-0 flex-1">
        <div className="mx-auto max-w-6xl space-y-8 px-4 py-8 md:px-10 md:py-12">{children}</div>
      </main>
    </div>
  );
}

export function PageHeader({ title, description, actions }: { title: string; description?: React.ReactNode; actions?: React.ReactNode }) {
  return (
    <div className="flex flex-wrap items-end justify-between gap-4">
      <div className="space-y-2">
        <h1 className="font-display text-3xl leading-[1.1] md:text-[2.25rem]">{title}</h1>
        {description && <p className="text-muted-foreground max-w-2xl text-[0.95rem] text-pretty">{description}</p>}
      </div>
      {actions && <div className="flex flex-wrap items-center gap-2">{actions}</div>}
    </div>
  );
}
