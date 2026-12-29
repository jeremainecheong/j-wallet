import { demoPin } from "@/lib/demo/config";
import type { Team } from "@/lib/team/team";
import type { Till } from "@/lib/till/types";
import { ChooseTill } from "./ChooseTill";
import { WhoIsIt } from "./WhoIsIt";

// What has to be answered before anything happens at a till: which one it is, then who stands at it. Null when both are known.
export function whoAndWhere(till: Till, team: Team): React.ReactNode {
  const shop = team.merchantId;
  if (till.registers.length > 0 && !till.register) return <ChooseTill shop={shop} registers={till.registers} />;
  if (till.staff.length > 0 && !till.person) return <WhoIsIt shop={shop} staff={till.staff} pin={demoPin(team.organisation.name)} />;
  return null;
}
