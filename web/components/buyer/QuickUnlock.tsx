"use client";

import { useEffect, useState, useSyncExternalStore } from "react";
import { toast } from "sonner";
import { Key, Loader2, ScanFace } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Skeleton } from "@/components/ui/skeleton";
import {
  PASSKEYS_QUERY,
  REMOVE_PASSKEY_MUTATION,
  type Passkey,
  type PasskeysData,
  type RemovePasskeyData,
  type RemovePasskeyVariables,
} from "@/graphql/passkeys";
import { setLocksHere, locksHere } from "@/lib/app/lock";
import { isPutOff, putOff } from "@/lib/app/later";
import { isInstalled } from "@/lib/app/platform";
import { graphql } from "@/lib/graphql";
import { passkeysWork, turnOnLock } from "@/lib/passkeys";

const never = () => () => {};
const day = (at: string) => new Date(at).toLocaleDateString(undefined, { month: "short", day: "numeric", year: "numeric" });

// Turns the lock on, says how it went, and calls back when it did.
function useTurnOn(done: (passkeys?: Passkey[]) => void) {
  const [busy, setBusy] = useState(false);
  async function turnOn() {
    setBusy(true);
    try {
      const outcome = await turnOnLock();
      if (outcome.kind === "done") {
        toast.success("Done. This device opens your wallet from now on.");
        done(outcome.passkeys);
      } else if (outcome.kind === "refused") toast.error(outcome.message);
    } catch (error) {
      toast.error(error instanceof Error ? error.message : "Something went wrong.");
    } finally {
      setBusy(false);
    }
  }
  return { busy, turnOn };
}

// In Account: whether this device asks for a face or finger, and every passkey that opens the wallet.
export function QuickUnlock() {
  const works = useSyncExternalStore(never, passkeysWork, () => false);
  const [state, setState] = useState<{ passkeys: Passkey[]; here: boolean } | "loading" | "failed">("loading");
  const [removing, setRemoving] = useState<Passkey | null>(null);
  const [asked, setAsked] = useState(0);
  const { busy, turnOn } = useTurnOn((passkeys) => {
    setState((now) => (typeof now === "string" ? now : { passkeys: passkeys ?? now.passkeys, here: true }));
  });

  useEffect(() => {
    const controller = new AbortController();
    graphql<PasskeysData>(PASSKEYS_QUERY, {}, { signal: controller.signal })
      .then(({ viewer }) => setState({ passkeys: viewer?.passkeys ?? [], here: viewer?.sessionLocks ?? false }))
      .catch(() => {
        if (!controller.signal.aborted) setState("failed");
      });
    return () => controller.abort();
  }, [asked]);

  if (state === "loading") return <Skeleton className="h-24 rounded-3xl" />;
  if (state === "failed") {
    return (
      <div className="surface flex items-center gap-3 p-4 text-sm">
        <span className="text-muted-foreground flex-1">Your passkeys did not load.</span>
        <Button size="sm" variant="outline" onClick={() => setAsked((n) => n + 1)}>
          Try again
        </Button>
      </div>
    );
  }
  return (
    <div className="surface divide-y px-4">
      <div className="flex flex-wrap items-center gap-x-4 gap-y-3 py-4">
        <ScanFace className="size-6 shrink-0" aria-hidden />
        <span className="min-w-0 flex-[1_1_12rem]">
          <span className="block text-sm font-medium">{state.here ? "On for this device" : "Open with your face or finger"}</span>
          <span className="text-muted-foreground block text-sm text-pretty">
            {state.here
              ? "Your wallet locks after five minutes without use. You stay signed in for 30 days."
              : works
                ? "Your wallet locks when you are not using it, and only you can open it. No code to type."
                : "This browser cannot do it here. Try the browser that came with your phone."}
          </span>
        </span>
        {!state.here && works && (
          <Button size="sm" onClick={() => void turnOn()} disabled={busy}>
            {busy && <Loader2 className="animate-spin" />} Turn on
          </Button>
        )}
      </div>
      {state.passkeys.map((passkey) => (
        <div key={passkey.id} className="flex items-center gap-4 py-3.5" data-testid="passkey">
          <Key className="text-muted-foreground mx-0.5 size-5 shrink-0" aria-hidden />
          <span className="min-w-0 flex-1">
            <span className="block truncate text-sm font-medium">{passkey.name}</span>
            <span className="text-muted-foreground block text-sm">
              {passkey.lastUsedAt ? `Last used ${day(passkey.lastUsedAt)}` : `Added ${day(passkey.createdAt)}`}
            </span>
          </span>
          <Button size="sm" variant="ghost" onClick={() => setRemoving(passkey)} aria-label={`Remove the passkey for ${passkey.name}`}>
            Remove
          </Button>
        </div>
      ))}
      {removing && (
        <RemoveDialog
          passkey={removing}
          onClose={() => setRemoving(null)}
          onRemoved={(passkeys) => {
            // With none left there is nothing to lock with, and the server replaced the session.
            if (passkeys.length === 0) setLocksHere(false);
            setState((now) => (typeof now === "string" ? now : { passkeys, here: now.here && passkeys.length > 0 }));
          }}
        />
      )}
    </div>
  );
}

function RemoveDialog({ passkey, onClose, onRemoved }: { passkey: Passkey; onClose: () => void; onRemoved: (left: Passkey[]) => void }) {
  const [busy, setBusy] = useState(false);
  async function remove() {
    setBusy(true);
    try {
      const { removePasskey } = await graphql<RemovePasskeyData, RemovePasskeyVariables>(REMOVE_PASSKEY_MUTATION, { input: { id: passkey.id } });
      if (!removePasskey.passkeys) throw new Error(removePasskey.errors[0]?.message);
      onRemoved(removePasskey.passkeys);
      onClose();
    } catch (error) {
      toast.error((error instanceof Error && error.message) || "Could not remove it. Try again.");
      setBusy(false);
    }
  }
  return (
    <Dialog open onOpenChange={(open) => !open && !busy && onClose()}>
      <DialogContent className="sm:max-w-sm">
        <DialogHeader>
          <DialogTitle>Remove this passkey?</DialogTitle>
          <DialogDescription>
            The one made on {passkey.name} stops opening your wallet. You can still sign in with an emailed code. To clear it from the
            device too, delete it in that device&apos;s password settings.
          </DialogDescription>
        </DialogHeader>
        <DialogFooter>
          <Button variant="outline" onClick={onClose} disabled={busy}>
            Keep it
          </Button>
          <Button variant="destructive" onClick={() => void remove()} disabled={busy}>
            {busy && <Loader2 className="animate-spin" />} Remove
          </Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}

// On the home view of the installed app, where the lock matters most. "Not now" keeps it away for two months.
export function QuickUnlockCard() {
  const offer = useSyncExternalStore(never, () => isInstalled() && passkeysWork() && !locksHere() && !isPutOff("unlock"), () => false);
  const [closed, setClosed] = useState(false);
  const { busy, turnOn } = useTurnOn(() => setClosed(true));
  if (closed || !offer) return null;
  return (
    <section aria-label="Quick unlock" className="surface flex items-start gap-4 p-4" data-testid="unlock-card">
      <ScanFace className="mt-0.5 size-8 shrink-0" aria-hidden />
      <div className="min-w-0 flex-1">
        <h2 className="font-semibold">Open with your face or finger</h2>
        <p className="text-muted-foreground mt-0.5 text-sm text-pretty">Your wallet locks when you are not using it, and only you can open it.</p>
        <div className="mt-3 flex flex-wrap gap-2">
          <Button size="sm" onClick={() => void turnOn()} disabled={busy}>
            {busy && <Loader2 className="animate-spin" />} Turn on
          </Button>
          <Button
            size="sm"
            variant="ghost"
            onClick={() => {
              putOff("unlock");
              setClosed(true);
            }}
          >
            Not now
          </Button>
        </div>
      </div>
    </section>
  );
}
