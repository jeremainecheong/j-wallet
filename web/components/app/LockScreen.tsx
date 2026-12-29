"use client";

import { Dialog as DialogPrimitive } from "radix-ui";
import { useCallback, useEffect, useRef, useState } from "react";
import { Loader2, ScanFace } from "@/components/icons";
import { LogoMark } from "@/components/shell/Logo";
import { Button } from "@/components/ui/button";
import { setLocksHere, unlocked } from "@/lib/app/lock";
import { signOut } from "@/lib/buyerSession";
import { signInWithPasskey } from "@/lib/passkeys";

// The whole screen, so nothing of the wallet shows. Nothing here says whose it is.
export function LockScreen() {
  const [busy, setBusy] = useState<"unlock" | "leave" | null>(null);
  const [error, setError] = useState<string | null>(null);
  const asked = useRef(false);

  const open = useCallback(async (byItself: boolean) => {
    setBusy("unlock");
    setError(null);
    try {
      const outcome = await signInWithPasskey();
      if (outcome.kind === "done") {
        setLocksHere(true);
        return unlocked(true);
      }
      // Some browsers only ask after a tap. That is not worth a red line.
      if (!byItself) setError(outcome.kind === "refused" ? outcome.message : "Not unlocked. Try again, or use an emailed code.");
    } catch (failed) {
      setError(failed instanceof Error ? failed.message : "Something went wrong.");
    }
    setBusy(null);
  }, []);

  useEffect(() => {
    if (asked.current) return;
    asked.current = true;
    void open(true);
  }, [open]);

  async function leave() {
    setBusy("leave");
    try {
      await signOut({ keepEmail: true });
    } catch (failed) {
      setError(failed instanceof Error ? failed.message : "Something went wrong.");
      return setBusy(null);
    }
    unlocked(false);
    window.dispatchEvent(new Event("jwallet:changed"));
  }

  return (
    <DialogPrimitive.Root open>
      <DialogPrimitive.Portal>
        <DialogPrimitive.Content
          className="bg-background fixed inset-0 z-[70] flex flex-col items-center justify-center overflow-y-auto px-6 py-10 pb-[max(2.5rem,env(safe-area-inset-bottom))] text-center outline-none"
          // The page itself first: Unlock is busy as this opens, and the other button should not be one Enter away.
          onOpenAutoFocus={(event) => {
            event.preventDefault();
            (event.currentTarget as HTMLElement).focus();
          }}
          onEscapeKeyDown={(event) => event.preventDefault()}
          onPointerDownOutside={(event) => event.preventDefault()}
          data-testid="lock-screen"
        >
          <LogoMark className="size-16 shadow-lg" />
          <DialogPrimitive.Title className="font-display mt-8 text-3xl">Your wallet is locked</DialogPrimitive.Title>
          <DialogPrimitive.Description className="text-muted-foreground mt-2 max-w-xs text-pretty">
            Open it with your face, finger or screen lock.
          </DialogPrimitive.Description>
          <div className="mt-8 w-full max-w-xs space-y-3">
            <Button size="lg" className="w-full" disabled={busy !== null} onClick={() => void open(false)}>
              {busy === "unlock" ? <Loader2 className="animate-spin" /> : <ScanFace />} Unlock
            </Button>
            {error && (
              <p role="alert" className="text-destructive text-sm text-pretty">
                {error}
              </p>
            )}
            {/* Never held up by the device's question, which may have been closed without telling us. */}
            <Button variant="ghost" size="lg" className="w-full" disabled={busy === "leave"} onClick={() => void leave()}>
              Use an emailed code instead
            </Button>
          </div>
        </DialogPrimitive.Content>
      </DialogPrimitive.Portal>
    </DialogPrimitive.Root>
  );
}
