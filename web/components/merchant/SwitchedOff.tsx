import { unstable_rethrow } from "next/navigation";
import { AlertCircle } from "@/components/icons";
import { Soon } from "@/components/shell/Soon";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { currentTeamOrNull, teamApi } from "@/lib/team/api";

// What jwallet can switch off for a shop (core's packs/features), and what its
// owner needs to know when it is.
const WORDS = {
  deals: "You cannot sell or add deals right now. Customers can still spend what they paid for.",
  gift_cards: "You cannot sell gift cards right now. Cards you already sold still work.",
  discounts: "Codes cannot be added or used right now. Orders that already have one keep their price.",
  subscriptions: "Nobody can join a plan right now. Your members keep theirs, and renewals go on.",
  online_store: "Your store page says it is not taking orders right now. Orders you already have go on.",
  invoices: "You cannot start or send one right now. Those you already sent can still be paid.",
  customer_messages: "No message goes out right now. What was on its way waits and goes on by itself.",
};

/** Says that a page's feature is paused, and nothing while it is on or when jwallet does not answer. */
export function SwitchedOff({ feature }: { feature: keyof typeof WORDS }) {
  return (
    <Soon>
      <Notice feature={feature} />
    </Soon>
  );
}

async function Notice({ feature }: { feature: keyof typeof WORDS }) {
  const team = await currentTeamOrNull();
  if (!team) return null;
  let missing: string[];
  try {
    ({ missing } = await teamApi<{ missing: string[] }>(`/app/organisations/${team.organisation.id}/features?merchant_id=${team.merchantId}`));
  } catch (error) {
    unstable_rethrow(error);
    return null;
  }
  if (!missing.includes(feature)) return null;
  return (
    <Alert>
      <AlertCircle />
      <AlertTitle className="line-clamp-none">We have paused this for a moment</AlertTitle>
      <AlertDescription>{WORDS[feature]}</AlertDescription>
    </Alert>
  );
}
