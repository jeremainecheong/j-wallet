import { Logo } from "./Logo";
import { SandboxBadge } from "./SandboxBadge";
import { ThemeToggle } from "./ThemeToggle";

// Header for the buyer pages: brand, sandbox marker, theme. Pages pass their
// own actions (sign out, wallet link) as children.
export function SiteHeader({ children }: { children?: React.ReactNode }) {
  return (
    <header className="bg-background/90 print:hidden sticky top-0 z-40 backdrop-blur-xl backdrop-saturate-150 dark:bg-transparent dark:backdrop-saturate-100">
      <div className="mx-auto flex h-16 max-w-5xl items-center gap-3 px-4 max-[22rem]:gap-1.5">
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
