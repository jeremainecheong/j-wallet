// What shops give back for paying, against edge_api's schema.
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

// usable is what a payment from the balance can use now. A card can use a little less (usableWith in lib/rewards.ts).
export type OrderReward = { shop: ShopReward; usable: Money };

export type RewardOutcome = { used: Money; earned: Money; stampsEarned: number; stamps: number; credit: Money };

// What a payment by card did, read once it is through. claimUntil is set while it belongs to nobody, because whoever paid
// has no account; stamps and credit are then 0.
export type EarnedReward = RewardOutcome & { merchantName: string; program: RewardProgram; claimUntil: string | null };

const PROGRAM_FIELDS = `program { kind every percentBps expiryMonths rewardAmount { amountMinor currency } minPurchase { amountMinor currency } }`;

const SHOP_REWARD_FIELDS = `
  merchantId merchantName stamps visits expiresAt
  credit { amountMinor currency }
  ${PROGRAM_FIELDS}
`;

export const ORDER_REWARD_FIELDS = `usable { amountMinor currency } shop { ${SHOP_REWARD_FIELDS} }`;

export const REWARD_OUTCOME_FIELDS = `
  stampsEarned stamps used { amountMinor currency } earned { amountMinor currency } credit { amountMinor currency }
`;

// guestToken instead of orderId for a payment made without an account.
export const EARNED_REWARD_QUERY = `
  query EarnedReward($orderId: ID, $guestToken: String) {
    earnedReward(orderId: $orderId, guestToken: $guestToken) { merchantName claimUntil ${REWARD_OUTCOME_FIELDS} ${PROGRAM_FIELDS} }
  }
`;

export type EarnedRewardData = { earnedReward: EarnedReward | null };
export type EarnedRewardVariables = { orderId?: string; guestToken?: string };

export const CLAIM_REWARD_MUTATION = `
  mutation ClaimReward($input: ClaimRewardInput!) { claimReward(input: $input) { errors { code message } } }
`;

export type ClaimRewardData = { claimReward: { errors: { code: string; message: string }[] } };
export type ClaimRewardVariables = { input: { guestToken: string; email: string } };

export const REWARDS_QUERY = `
  query Rewards { viewer { id rewards { ${SHOP_REWARD_FIELDS} } } }
`;

export type RewardsData = { viewer: { id: string; rewards: ShopReward[] } | null };
