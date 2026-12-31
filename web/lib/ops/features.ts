// The switches staff turn features on and off with, and the words for them.
// The shapes are ruby/edge_api/app/lib/feature_json.rb's.

export type Feature = {
  key: string;
  name: string;
  about: string;
  /** What stops when it is off, and what goes on. */
  off: string;
  /** How the work is done rather than what a shop can do. */
  inside: boolean;
  stopped: boolean;
  percentage: number;
  shops_on: number;
  shops_off: number;
  version: number;
  updated_at: string | null;
};
export type ShopFeature = Feature & { on: boolean; because: "stopped" | "shop" | "percentage" };
export type FeatureShop = { id: string; name: string; mode: string; on: boolean };
export type FeatureChange = {
  id: string;
  action: Change;
  percentage: number;
  note: string;
  shop: string | null;
  /** Null when the switch turned itself off. */
  by: string | null;
  at: string;
};
export type FeaturePage = { feature: Feature; may_act: boolean; shops: FeatureShop[]; changes: FeatureChange[] };

export const CHANGES = ["STOP", "START", "PERCENTAGE", "SHOP_ON", "SHOP_OFF", "SHOP_CLEAR"] as const;
export type Change = (typeof CHANGES)[number];

export const featurePath = (key: string) => `/features/${key}`;
export const isFeatureKey = (key: string) => /^[a-z_]{1,40}$/.test(key);

/** The usual way up. Any other share can only be set from the command line. */
export const SHARES = [0, 1, 10, 50, 100];
export const shareWords = (share: number) => (share === 100 ? "Every shop" : share === 0 ? "No shop, except those chosen below" : `${share}% of shops`);

const shops = (count: number) => (count === 1 ? "1 shop" : `${count.toLocaleString("en-US")} shops`);

type Standing = Pick<Feature, "stopped" | "percentage" | "shops_on" | "shops_off">;

/** Who has it now, in a few words. */
export function whoHasIt({ stopped, percentage, shops_on, shops_off }: Standing): string {
  if (stopped) return "Off for everyone";
  if (percentage === 100) return shops_off ? `On, except at ${shops(shops_off)}` : "On for everyone";
  if (percentage === 0) return shops_on ? `On at ${shops(shops_on)}` : "Not on yet";
  return `On at ${percentage}% of shops${shops_on ? `, and ${shops(shops_on)} chosen` : ""}`;
}

/** Names a tone in StatusBadge. */
export const toneOf = (feature: Standing) => (feature.stopped ? "failed" : feature.percentage === 100 ? "active" : feature.percentage || feature.shops_on ? "in_transit" : "off");

export function describeChange({ action, percentage, shop }: Pick<FeatureChange, "action" | "percentage" | "shop">): string {
  switch (action) {
    case "STOP":
      return "Turned off for everyone";
    case "START":
      return "Turned on again";
    case "PERCENTAGE":
      return percentage === 100 ? "Given to every shop" : percentage === 0 ? "Kept to chosen shops" : `Given to ${percentage}% of shops`;
    case "SHOP_ON":
      return `Turned on for ${shop}`;
    case "SHOP_OFF":
      return `Turned off for ${shop}`;
    case "SHOP_CLEAR":
      return `${shop} goes with the other shops again`;
  }
}

export const BECAUSE: Record<ShopFeature["because"], string> = {
  stopped: "Off for everyone",
  shop: "Chosen for this shop",
  percentage: "Like other shops",
};
