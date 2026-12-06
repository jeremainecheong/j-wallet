import { Suspense } from "react";
import { Logo } from "./Logo";
import { ConsoleNav, ConsoleNavLinks, type NavItem } from "./ConsoleNav";
import { SandboxBadge } from "./SandboxBadge";
import { ThemeToggle } from "./ThemeToggle";

// The sidebar layout shared by the merchant dashboard and the ops console.
export function ConsoleShell({
  area,
  items,
  footer,
  children,
}: {
  area: string;
  items: NavItem[];
  footer?: React.ReactNode;
  children: React.ReactNode;
}) {
  return (
    <div className="flex min-h-dvh flex-col md:flex-row">
      <aside className="bg-sidebar text-sidebar-foreground border-sidebar-border flex shrink-0 flex-col border-b md:sticky md:top-0 md:h-dvh md:w-60 md:border-r md:border-b-0">
        <div className="flex h-14 items-center gap-2 px-4">
          <Logo suffix={area} />
          <div className="ml-auto md:hidden">
            <ThemeToggle />
          </div>
        </div>
        <Suspense fallback={<ConsoleNavLinks items={items} pathname={null} />}>
          <ConsoleNav items={items} />
        </Suspense>
        <div className="mt-auto hidden items-center gap-2 border-t p-3 md:flex">
          <SandboxBadge />
          <div className="ml-auto flex items-center gap-1">
            {footer}
            <ThemeToggle />
          </div>
        </div>
      </aside>
      <main className="min-w-0 flex-1">
        <div className="mx-auto max-w-6xl space-y-6 px-4 py-8 md:px-8">{children}</div>
      </main>
    </div>
  );
}

export function PageHeader({ title, description, actions }: { title: string; description?: React.ReactNode; actions?: React.ReactNode }) {
  return (
    <div className="flex flex-wrap items-end justify-between gap-4">
      <div className="space-y-1">
        <h1 className="text-2xl font-semibold tracking-tight">{title}</h1>
        {description && <p className="text-muted-foreground max-w-2xl text-sm">{description}</p>}
      </div>
      {actions && <div className="flex items-center gap-2">{actions}</div>}
    </div>
  );
}
