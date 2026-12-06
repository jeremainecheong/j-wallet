import Link from "next/link";
import { Wallet } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { SiteHeader } from "./SiteHeader";

// walletLink is off on the wallet itself, which has its own tab bar.
export function BuyerShell({ children, walletLink = true }: { children: React.ReactNode; walletLink?: boolean }) {
  return (
    <div className="bg-aurora flex min-h-dvh flex-col">
      <SiteHeader>
        {walletLink && (
          <Button asChild variant="ghost" size="sm">
            <Link href="/wallet">
              <Wallet /> Wallet
            </Link>
          </Button>
        )}
      </SiteHeader>
      <main className="mx-auto w-full max-w-5xl flex-1 px-4 py-6 md:py-10">{children}</main>
    </div>
  );
}
