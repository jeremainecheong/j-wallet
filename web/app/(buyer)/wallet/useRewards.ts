"use client";

import { useEffect, useState } from "react";
import { REWARDS_QUERY, type RewardsData, type ShopReward } from "@/graphql/rewards";
import { graphql } from "@/lib/graphql";

// Where the buyer stands at each shop. An extra on the home view, so a failed read leaves the last answer, or nothing.
export function useRewards(version: number): ShopReward[] | null {
  const [rewards, setRewards] = useState<ShopReward[] | null>(null);
  useEffect(() => {
    const controller = new AbortController();
    graphql<RewardsData>(REWARDS_QUERY, {}, { signal: controller.signal })
      .then(({ viewer }) => setRewards(viewer?.rewards ?? []))
      .catch(() => {});
    return () => controller.abort();
  }, [version]);
  return rewards;
}
