import Link from "next/link";
import { Wallet } from "lucide-react";
import { Button } from "@/components/ui/button";
import { SiteHeader } from "./SiteHeader";

export function BuyerShell({ children }: { children: React.ReactNode }) {
  return (
    <div className="flex min-h-dvh flex-col">
      <SiteHeader>
        <Button asChild variant="ghost" size="sm">
          <Link href="/wallet">
            <Wallet /> Wallet
          </Link>
        </Button>
      </SiteHeader>
      <main className="mx-auto w-full max-w-5xl flex-1 px-4 py-10">{children}</main>
    </div>
  );
}
