import { Logo } from "./Logo";
import { SandboxBadge } from "./SandboxBadge";
import { ThemeToggle } from "./ThemeToggle";
import { cn } from "@/lib/utils";

// Header for the buyer pages: brand, sandbox marker, theme. Pages pass their
// own actions (sign out, wallet link) as children. wide follows a page that needs the room.
export function SiteHeader({ children, wide = false, className }: { children?: React.ReactNode; wide?: boolean; className?: string }) {
  return (
    <header className={cn("bg-background/90 print:hidden sticky top-0 z-40 backdrop-blur-xl backdrop-saturate-150 dark:backdrop-saturate-100", className)}>
      <div className={cn("mx-auto flex h-16 items-center gap-3 px-4 max-[22rem]:gap-1.5", wide ? "max-w-7xl" : "max-w-5xl")}>
        <Logo className="text-(--logo)" />
        <SandboxBadge className="max-[22rem]:hidden" />
        <div className="ml-auto flex items-center gap-1">
          {children}
          <ThemeToggle />
        </div>
      </div>
    </header>
  );
}
