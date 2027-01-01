"use client";

import { useState } from "react";
import { AlertCircle } from "@/components/icons";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import type { ActionResult } from "@/lib/actionResult";

export function FormError({ state }: { state: ActionResult<object> }) {
  if (!state || state.ok) return null;
  return (
    <Alert variant="destructive">
      <AlertCircle />
      <AlertTitle>{state.retry || state.unsure ? "We could not confirm this" : "That did not go through"}</AlertTitle>
      <AlertDescription>
        {state.error}
        {state.retry && " Submitting again is safe; it will not happen twice."}
        {state.unsure && " It may have gone through all the same, so look before you try again."}
      </AlertDescription>
    </Alert>
  );
}

// A fresh idempotency key per request: kept while the outcome is unknown so a
// retry replays, replaced once the API answered definitely. Made on submit so
// prerendering never sees a random value.
export function useRequestKey(state: ActionResult<object>, action: (form: FormData) => void) {
  const [key, setKey] = useState<string | null>(null);
  const [seen, setSeen] = useState(state);
  if (state !== seen) {
    setSeen(state);
    if (state && (state.ok || !state.retry)) setKey(null);
  }
  return (form: FormData) => {
    const current = key ?? crypto.randomUUID();
    if (!key) setKey(current);
    form.set("idempotencyKey", current);
    action(form);
  };
}

// Dialogs keep their action state after closing; opening again starts fresh
// by hiding the state that was showing when the dialog closed.
export function useDialogState<T>(state: T, pending: boolean) {
  const [open, setOpen] = useState(false);
  const [dismissed, setDismissed] = useState<T | null>(null);
  const onOpenChange = (next: boolean) => {
    if (pending) return;
    if (!next) setDismissed(state);
    setOpen(next);
  };
  return { open, onOpenChange, shown: state === dismissed ? null : state, close: () => onOpenChange(false) };
}
