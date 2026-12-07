"use client";

import { restMoney } from "@/lib/merchant/format";
import { useCountUp } from "./useCountUp";

// A REST minor-unit amount that counts up from zero when it first appears.
export function CountUpMoney({ amount, currency }: { amount: number; currency: string }) {
  const shown = useCountUp(amount, { fromZero: true });
  return <>{restMoney(shown, currency)}</>;
}
