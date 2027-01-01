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
import { MemberCard } from "@/components/buyer/MemberCard";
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
import { cn } from "@/lib/utils";
import { CopyField, LevelRow, Section, Tab, ViewHeader } from "./parts";

const ROW = "pressable focus-visible:ring-ring/50 flex min-h-15 w-full items-center justify-between gap-3.5 text-left text-[0.95rem] font-medium outline-none focus-visible:rounded-xl focus-visible:ring-[3px]";

export function AccountView({ buyerId, email, onSignOut }: { buyerId: string; email: string | null; onSignOut: () => void }) {
  return (
    <Tab
      side={
        <>
          <ViewHeader title="Account" />
          <div className="mt-6 lg:mt-8">
            <MemberCard buyerId={buyerId} email={email} />
          </div>
        </>
      }
    >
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
        <div className="surface space-y-3 pt-4">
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
      <Section title="Help and signing out">
        <div className="surface divide-y">
          <Link href="/help" className={ROW}>
            Help and contact <ChevronRight className="text-muted-foreground size-5" aria-hidden />
          </Link>
          <button type="button" onClick={onSignOut} className={ROW}>
            Sign out <LogOut className="text-muted-foreground size-5" aria-hidden />
          </button>
          {email && <SignOutEverywhere onDone={onSignOut} />}
        </div>
      </Section>
      {email && (
        <Section title="Your data">
          <YourData />
        </Section>
      )}
    </Tab>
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
      <DialogTrigger asChild>
        <button type="button" className={cn(ROW, "text-destructive")}>
          Sign out of all devices
        </button>
      </DialogTrigger>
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
