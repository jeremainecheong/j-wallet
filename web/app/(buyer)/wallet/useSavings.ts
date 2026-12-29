"use client";

import { useEffect, useState } from "react";
import type { Schedule } from "@/graphql/schedules";
import { SAVINGS_QUERY, type Savings, type SavingsData } from "@/graphql/savings";
import { graphql } from "@/lib/graphql";

export type SavingsState = { savings: Savings | null; schedules: Schedule[] | null; failed: boolean };

// The wallet's pots, round-ups and planned payments. A new version reads them again; a failed read keeps the last answer.
export function useSavings(currency: string, version: number): SavingsState {
  const [state, setState] = useState<SavingsState>({ savings: null, schedules: null, failed: false });
  useEffect(() => {
    const controller = new AbortController();
    graphql<SavingsData, { currency: string }>(SAVINGS_QUERY, { currency }, { signal: controller.signal })
      .then(({ viewer }) => viewer && setState({ savings: viewer.wallet.savings, schedules: viewer.wallet.schedules, failed: false }))
      .catch(() => {
        if (!controller.signal.aborted) setState((now) => ({ ...now, failed: true }));
      });
    return () => controller.abort();
  }, [currency, version]);
  return state;
}
