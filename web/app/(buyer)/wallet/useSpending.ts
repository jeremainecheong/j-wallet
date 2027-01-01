import { useCallback, useEffect, useState } from "react";
import { SPENDING_QUERY, type Spending, type SpendingData, type SpendingVariables } from "@/graphql/spending";
import { graphql } from "@/lib/graphql";
import { timeZone } from "./WhenField";

// What went to shops, month by month, with the budgets. Read again whenever the wallet's version changes.
export function useSpending(currency: string, version: number) {
  const [spending, setSpending] = useState<Spending | null>(null);
  const [failed, setFailed] = useState(false);
  const [again, setAgain] = useState(0);
  const reload = useCallback(() => setAgain((n) => n + 1), []);

  useEffect(() => {
    const controller = new AbortController();
    graphql<SpendingData, SpendingVariables>(SPENDING_QUERY, { currency, timeZone: timeZone() }, { signal: controller.signal })
      .then(({ viewer }) => {
        setSpending(viewer?.wallet.spending ?? null);
        setFailed(false);
      })
      .catch(() => !controller.signal.aborted && setFailed(true));
    return () => controller.abort();
  }, [currency, version, again]);

  return { spending, failed, reload };
}
