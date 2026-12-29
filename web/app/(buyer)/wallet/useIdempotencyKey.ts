"use client";

import { useRef } from "react";
import { noAnswer } from "@/lib/app/unsent";

// One idempotency key per distinct request. Retrying the same request after an
// unknown outcome reuses the key (so it cannot happen twice); a changed request
// or a settled one gets a fresh key.
export function useIdempotencyKey() {
  const current = useRef<{ fingerprint: string; key: string } | null>(null);
  // An earlier try got no answer, so it may have gone through.
  const unsure = useRef(false);
  return {
    keyFor(fingerprint: string): string {
      if (current.current?.fingerprint !== fingerprint) current.current = { fingerprint, key: crypto.randomUUID() };
      return current.current.key;
    },
    settle() {
      current.current = null;
      unsure.current = false;
    },
    // jwallet answered, with this refusal if any. RETRY is the one that does not say what happened.
    answered(refusal?: string) {
      if (refusal === "RETRY") unsure.current = true;
      else this.settle();
    },
    // No answer came. Returns what to tell the person.
    unanswered(error: unknown): string {
      const told = noAnswer(error, unsure.current);
      unsure.current = told.unsure;
      return told.message;
    },
  };
}
