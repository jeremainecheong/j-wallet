"use client";

import { useState } from "react";
import type { UserError } from "@/graphql/checkout";
import { useIdempotencyKey } from "./useIdempotencyKey";

// Runs a wallet mutation with the shared rules: a definite answer settles the
// key; an unknown outcome keeps it so "Try again" cannot move money twice.
export function useWalletMove() {
  const keys = useIdempotencyKey();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function run<T>(fingerprint: string, call: (key: string) => Promise<{ errors: UserError[] } & T>) {
    setBusy(true);
    setError(null);
    try {
      const result = await call(keys.keyFor(fingerprint));
      const [refusal] = result.errors;
      if (refusal?.code !== "RETRY") keys.settle();
      if (!refusal) return result;
      setError(refusal.message);
      return null;
    } catch (err) {
      setError(`${err instanceof Error ? err.message : "Something went wrong."} You can safely try again.`);
      return null;
    } finally {
      setBusy(false);
    }
  }

  return { busy, error, setError, run };
}
