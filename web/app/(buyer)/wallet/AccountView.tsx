"use client";

import { ChevronRight, Loader2, LogOut } from "@/components/icons";
import Link from "next/link";
import { useState } from "react";
import { toast } from "sonner";
import { InstallRow } from "@/components/app/InstallCard";
import { PhoneNotifications } from "@/components/app/PhoneNotifications";
import { BlockedPeople } from "@/components/buyer/BlockedPeople";
import { EmailPreferences } from "@/components/buyer/EmailPreferences";
import { YourData } from "@/components/buyer/YourData";
import { QuickUnlock } from "@/components/buyer/QuickUnlock";
import { Shops } from "@/components/buyer/Shops";
import { Coin } from "@/components/brand/Coin";
import { ThemeToggle } from "@/components/shell/ThemeToggle";
import { Button } from "@/components/ui/button";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
  DialogTrigger,
} from "@/components/ui/dialog";
import { SIGN_OUT_EVERYWHERE_MUTATION, type SignOutEverywhereData } from "@/graphql/auth";
import { buyerPush } from "@/lib/buyer/push";
import { graphql } from "@/lib/graphql";
import { CopyField, LevelRow, Section, ViewHeader } from "./parts";

export function AccountView({ buyerId, email, onSignOut }: { buyerId: string; email: string | null; onSignOut: () => void }) {
  return (
    <div className="space-y-6">
      <ViewHeader title="Account" />
      <div className="surface flex items-center gap-4 p-4">
        <Coin name={email ?? "Guest"} className="size-14 text-2xl" />
        <span className="min-w-0 flex-1">
          <span className="block truncate font-medium" data-testid="viewer-email">
            {email ?? "Sandbox guest"}
          </span>
          <span className="text-muted-foreground block text-sm">
            {email ? "Signs in with a one-time code" : "Sign in with your email to keep this wallet"}
          </span>
        </span>
      </div>
      <Section title="Account level">
        <LevelRow always />
      </Section>
      {email && (
        <Section title="Quick unlock">
          <QuickUnlock />
        </Section>
      )}
      <InstallRow />
      <Section title="Your buyer id">
        <div className="surface space-y-3 p-4">
          <p className="text-muted-foreground text-sm">Share it so someone can send you money.</p>
          <CopyField value={buyerId} />
        </div>
      </Section>
      {email && (
        <Section title="Notifications">
          <PhoneNotifications api={buyerPush} who={buyerId} />
        </Section>
      )}
      {email && (
        <Section title="Emails">
          <EmailPreferences />
        </Section>
      )}
      {email && <Shops />}
      {email && <BlockedPeople />}
      <div className="surface divide-y">
        <div className="flex items-center justify-between px-4 py-2">
          <span className="text-sm font-medium">Appearance</span>
          <ThemeToggle />
        </div>
        <Link href="/help" className="hover:bg-muted/50 flex items-center justify-between px-4 py-3.5 text-sm font-medium">
          Help and contact <ChevronRight className="text-muted-foreground size-4" aria-hidden />
        </Link>
        <button
          type="button"
          onClick={onSignOut}
          className="text-destructive hover:bg-muted/50 flex w-full items-center gap-2 rounded-b-2xl px-4 py-3.5 text-sm font-medium"
        >
          <LogOut className="size-4" aria-hidden /> Sign out
        </button>
      </div>
      {email && (
        <Section title="Your data">
          <YourData />
        </Section>
      )}
      {email && <SignOutEverywhere onDone={onSignOut} />}
    </div>
  );
}

// Ends the buyer's sessions on every device, this one included.
function SignOutEverywhere({ onDone }: { onDone: () => void }) {
  const [open, setOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  async function confirm() {
    setBusy(true);
    try {
      const { signOutEverywhere: result } = await graphql<SignOutEverywhereData>(SIGN_OUT_EVERYWHERE_MUTATION);
      if (!result.signedOut) {
        toast.error(result.errors[0]?.message ?? "Could not sign out everywhere. Try again.");
        return;
      }
      setOpen(false);
      toast.success("Signed out on every device");
      onDone();
    } catch {
      toast.error("Could not reach jwallet. Check your connection and try again.");
    } finally {
      setBusy(false);
    }
  }
  return (
    <Dialog open={open} onOpenChange={(next) => !busy && setOpen(next)}>
      <div className="px-4 text-center">
        <DialogTrigger asChild>
          <button type="button" className="text-muted-foreground hover:text-foreground text-sm underline-offset-4 hover:underline">
            Sign out of all devices
          </button>
        </DialogTrigger>
      </div>
      <DialogContent className="sm:max-w-sm">
        <DialogHeader>
          <DialogTitle>Sign out everywhere?</DialogTitle>
          <DialogDescription>
            Every phone and browser signed in to this wallet is signed out, this one too. Your balance and saved cards stay.
          </DialogDescription>
        </DialogHeader>
        <DialogFooter>
          <Button variant="outline" onClick={() => setOpen(false)} disabled={busy}>
            Cancel
          </Button>
          <Button variant="destructive" onClick={confirm} disabled={busy}>
            {busy && <Loader2 className="animate-spin" />}
            Sign out everywhere
          </Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}
