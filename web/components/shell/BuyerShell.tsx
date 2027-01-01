import Link from "next/link";
import { Mail, Wallet } from "@/components/icons";
import { AppLock } from "@/components/app/AppLock";
import { AppRuntime } from "@/components/app/AppRuntime";
import { BankStep } from "@/components/buyer/BankStep";
import { Button } from "@/components/ui/button";
import { cn } from "@/lib/utils";
import { Afresh } from "./Afresh";
import { SiteHeader } from "./SiteHeader";

// What a customer sees: the wallet, and paying with it. The wallet lies on a pale ground; everything else is on white.
// walletLink is off on the wallet itself, which has its own tab bar. The inbox
// holds the demo's emails; beside the wallet link there is no room for it on a phone.
export function BuyerShell({
  children,
  walletLink = true,
  inboxLink = true,
  wide = false,
  desk = false,
  kept = false,
}: {
  children: React.ReactNode;
  walletLink?: boolean;
  inboxLink?: boolean;
  // A page with a lot beside each other, such as a shop's shelves.
  wide?: boolean;
  // A sheet of paper lies on it, so the ground is not white.
  desk?: boolean;
  // Also a link finds it as it was left: the wallet, there at once, and an order somebody is still choosing for.
  kept?: boolean;
}) {
  return (
    <div className="flex min-h-dvh flex-col">
      {(!walletLink || desk) && <div aria-hidden className={cn("fixed inset-0 -z-10 print:hidden", desk ? "bg-vault" : "wallet-ground")} />}
      <SiteHeader wide={wide} className={desk ? "bg-vault backdrop-saturate-100" : undefined}>
        {inboxLink && (
          <Button asChild variant="ghost" size="sm" className={walletLink ? "max-sm:hidden" : undefined}>
            <Link href="/inbox">
              <Mail /> Inbox
            </Link>
          </Button>
        )}
        {walletLink && (
          <Button asChild variant="ghost" size="sm">
            <Link href="/wallet">
              <Wallet /> Wallet
            </Link>
          </Button>
        )}
      </SiteHeader>
      <AppRuntime />
      <main className={cn("mx-auto w-full flex-1 px-4 pt-4 pb-6 md:pt-2 md:pb-14", wide ? "max-w-7xl" : "max-w-5xl")}>
        {kept ? children : <Afresh>{children}</Afresh>}
      </main>
      <BankStep />
      <AppLock />
    </div>
  );
}
