import { BadgeCheck, ShieldAlert, ShieldCheck } from "@/components/icons";
import { Badge } from "@/components/ui/badge";
import type { BuyerTier } from "@/graphql/identity";
import { TIER_LABEL } from "@/lib/identity";

const LOOK = {
  UNVERIFIED: { variant: "warning", icon: ShieldAlert },
  BASIC: { variant: "info", icon: ShieldCheck },
  VERIFIED: { variant: "success", icon: BadgeCheck },
} as const;

// The buyer's KYC tier as a small badge.
export function IdentityBadge({ tier, className }: { tier: BuyerTier; className?: string }) {
  const { variant, icon: Icon } = LOOK[tier];
  return (
    <Badge variant={variant} className={className} data-testid="identity-tier">
      <Icon aria-hidden /> {TIER_LABEL[tier]}
    </Badge>
  );
}
