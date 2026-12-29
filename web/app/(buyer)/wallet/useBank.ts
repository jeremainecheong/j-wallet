"use client";

import { useEffect, useState } from "react";
import { BANK_QUERY, type BankData, type BankFunding } from "@/graphql/bank";
import { graphql } from "@/lib/graphql";

// Bank accounts and the money from them, read once and shared by the views. null while loading; a guest has none.
// A new version reads it again.
export function useBank(hasAccount: boolean, currency: string, version: number) {
  const [bank, setBank] = useState<BankFunding | null>(null);
  const [failed, setFailed] = useState(false);

  useEffect(() => {
    if (!hasAccount) return;
    const controller = new AbortController();
    graphql<BankData, { currency: string }>(BANK_QUERY, { currency }, { signal: controller.signal })
      .then(({ viewer }) => {
        setBank(viewer?.wallet.bank ?? null);
        setFailed(false);
      })
      .catch(() => {
        if (!controller.signal.aborted) setFailed(true);
      });
    return () => controller.abort();
  }, [hasAccount, currency, version]);

  return { bank, failed };
}
export type Bank = ReturnType<typeof useBank>;
