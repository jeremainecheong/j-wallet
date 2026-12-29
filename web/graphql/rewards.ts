// What shops give back for paying from the balance, against edge_api's schema.
import type { Money } from "@/lib/money";

export type RewardProgram = {
  kind: "STAMPS" | "CASHBACK";
  // STAMPS: every Nth visit is on the shop, up to rewardAmount.
  every: number | null;
  rewardAmount: Money | null;
  // CASHBACK: the share given back, in hundredths of a percent.
  percentBps: number | null;
  minPurchase: Money;
  expiryMonths: number;
};

// Where the buyer stands at one shop. program is null once the shop has stopped; credit can still be spent.
export type ShopReward = {
  merchantId: string;
  merchantName: string | null;
  program: RewardProgram | null;
  stamps: number;
  credit: Money;
  visits: number;
  expiresAt: string | null;
};

// usable is what this order can use now.
export type OrderReward = { shop: ShopReward; usable: Money };

export type RewardOutcome = { used: Money; earned: Money; stampsEarned: number; stamps: number; credit: Money };

const SHOP_REWARD_FIELDS = `
  merchantId merchantName stamps visits expiresAt
  credit { amountMinor currency }
  program { kind every percentBps expiryMonths rewardAmount { amountMinor currency } minPurchase { amountMinor currency } }
`;

export const ORDER_REWARD_FIELDS = `usable { amountMinor currency } shop { ${SHOP_REWARD_FIELDS} }`;

export const REWARD_OUTCOME_FIELDS = `
  stampsEarned stamps used { amountMinor currency } earned { amountMinor currency } credit { amountMinor currency }
`;

export const REWARDS_QUERY = `
  query Rewards { viewer { id rewards { ${SHOP_REWARD_FIELDS} } } }
`;

export type RewardsData = { viewer: { id: string; rewards: ShopReward[] } | null };
