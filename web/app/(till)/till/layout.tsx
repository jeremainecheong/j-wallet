import type { Metadata, Viewport } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { LayoutDashboard } from "@/components/icons";
import { SandboxBadge } from "@/components/shell/SandboxBadge";
import { ThemeToggle } from "@/components/shell/ThemeToggle";
import { BusinessMenu } from "@/components/team/BusinessMenu";
import { AtTheTill } from "@/components/till/AtTheTill";
import { SoundToggle } from "@/components/till/SoundToggle";
import { PassWatch } from "@/components/till/PassWatch";
import { TillNav, type TillTab } from "@/components/till/TillNav";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import { currentTeamOrNull } from "@/lib/team/api";
import { can, seesTakings } from "@/lib/team/team";
import { openTill, passesToday } from "@/lib/till/api";

// Its own manifest, so a tablet at the counter opens straight to the till from its home screen.
export const metadata: Metadata = { title: { template: "%s · jwallet till", default: "Till · jwallet" }, robots: { index: false }, manifest: "/till.webmanifest" };
// The browser's own bar goes on from the till's.
export const viewport: Viewport = {
  themeColor: [
    { media: "(prefers-color-scheme: light)", color: "#e6ece3" },
    { media: "(prefers-color-scheme: dark)", color: "#1a201b" },
  ],
};

// The counter's own screen: one slim bar, then all the room for ringing up.
export default function TillLayout({ children }: { children: React.ReactNode }) {
  return (
    <div className="flex min-h-dvh flex-col">
      <header className="print:hidden bg-vault flex flex-wrap items-center gap-x-4 gap-y-1 px-4 py-2 pt-[max(0.5rem,env(safe-area-inset-top))] md:px-6">
        <Suspense
          fallback={
            <>
              <Skeleton className="size-9 rounded-full bg-white/10" />
              <Skeleton className="h-11 w-64 max-w-full rounded-full bg-white/10 max-sm:order-last max-sm:w-full" />
            </>
          }
        >
          <Shop />
        </Suspense>
        {/* As high as it will be once the seller's name is there, or everything below would move. */}
        <div className="[&_button:hover]:bg-white/10 [&_a:hover]:bg-white/10 [&_button:hover]:text-vault-foreground [&_a:hover]:text-vault-foreground ml-auto flex min-h-10 items-center gap-1 lg:min-h-11.5">
          <Suspense fallback={null}>
            <Seller />
          </Suspense>
          <SandboxBadge className="max-xl:hidden" />
          <SoundToggle />
          <ThemeToggle />
        </div>
      </header>
      <main className="flex flex-1 flex-col">{children}</main>
    </div>
  );
}

// Who is selling, and at which till. Nothing for a shop that keeps track of neither, or when it cannot be read: the page says why.
async function Seller() {
  const team = await currentTeamOrNull();
  if (!team || !can(team, "till.sell")) return null;
  const till = await openTill(team.merchantId).catch(() => null);
  const register = till?.registers.find((one) => one.id === till.register);
  if (!till || (!till.person && !register)) return null;
  return <AtTheTill shop={team.merchantId} person={till.person} register={register ?? null} several={till.registers.length > 1} clock={till.clock} />;
}

async function Shop() {
  const team = await currentTeamOrNull();
  if (!team) return <span className="font-medium">Till</span>;
  const sees = can(team, "business.view");
  // Only a shop whose plans include something has passes to look at. The till works without them.
  const passes = await passesToday(team.merchantId).catch(() => null);
  const offered = passes !== null && (passes.offered || passes.uses.length > 0);
  const tabs: TillTab[] = [
    ...(can(team, "till.sell") ? [{ href: "/till", label: "Sell" }] : []),
    { href: "/till/orders", label: "Orders" },
    { href: "/till/sales", label: "Sales" },
    ...(offered ? [{ href: "/till/passes", label: "Passes" }] : []),
    ...(seesTakings(team) ? [{ href: "/till/day", label: "Today" }] : []),
    ...(can(team, "location.run") ? [{ href: "/till/staff", label: "Staff" }] : []),
    { href: "/till/items", label: "Items" },
  ];
  return (
    <>
      <div className="big-text:flex-none flex min-w-0 items-center gap-2.5 max-sm:flex-1">
        <BusinessMenu team={team} compact />
        <span className="truncate font-medium sm:max-w-[9.5rem] big-text:max-w-[38vw] big-text:text-[6.2vw] sm:max-lg:sr-only lg:max-w-40 xl:max-w-56">{team.organisation.name}</span>
      </div>
      <div className="max-sm:order-last max-sm:w-full">
        <TillNav tabs={tabs} shop={team.merchantId} />
        {offered && can(team, "till.sell") && <PassWatch shop={team.merchantId} first={passes} />}
      </div>
      {sees && (
        <Button asChild variant="ghost" size="icon" className="hover:text-vault-foreground order-2 hover:bg-white/10 max-sm:-ml-3 sm:order-none">
          <Link href="/dashboard" aria-label="Back to the dashboard" title="Back to the dashboard">
            <LayoutDashboard />
          </Link>
        </Button>
      )}
    </>
  );
}
