import Link from "next/link";
import { Mail, Wallet } from "@/components/icons";
import { AppLock } from "@/components/app/AppLock";
import { AppRuntime } from "@/components/app/AppRuntime";
import { BankStep } from "@/components/buyer/BankStep";
import { Button } from "@/components/ui/button";
import { SiteHeader } from "./SiteHeader";
import { AlwaysBurgundy } from "./ThemeProvider";

// Everything a customer sees is burgundy, whatever their theme: the wallet, and paying with it.
// walletLink is off on the wallet itself, which has its own tab bar. The inbox
// holds the demo's emails; beside the wallet link there is no room for it on a phone.
export function BuyerShell({
  children,
  walletLink = true,
  inboxLink = true,
}: {
  children: React.ReactNode;
  walletLink?: boolean;
  inboxLink?: boolean;
}) {
  return (
    <div className="flex min-h-dvh flex-col">
      <AlwaysBurgundy />
      <div aria-hidden className="wallet-ground fixed inset-0 -z-10 print:hidden" />
      <SiteHeader>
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
      <main className="mx-auto w-full max-w-5xl flex-1 px-4 pt-4 pb-6 md:pt-2 md:pb-10">{children}</main>
      <BankStep />
      <AppLock />
    </div>
  );
}
