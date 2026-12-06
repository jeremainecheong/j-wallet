"use client";

import { useRef } from "react";

// One idempotency key per distinct request. Retrying the same request after an
// unknown outcome reuses the key (so it cannot happen twice); a changed request
// or a settled one gets a fresh key.
export function useIdempotencyKey() {
  const current = useRef<{ fingerprint: string; key: string } | null>(null);
  return {
    keyFor(fingerprint: string): string {
      if (current.current?.fingerprint !== fingerprint) current.current = { fingerprint, key: crypto.randomUUID() };
      return current.current.key;
    },
    settle() {
      current.current = null;
    },
  };
}
