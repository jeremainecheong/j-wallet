import type { Till } from "@/lib/till/types";
import { ChooseTill } from "./ChooseTill";
import { WhoIsIt } from "./WhoIsIt";

// What has to be answered before anything happens at a till: which one it is, then who stands at it. Null when both are known.
export function whoAndWhere(till: Till, shop: string): React.ReactNode {
  if (till.registers.length > 0 && !till.register) return <ChooseTill shop={shop} registers={till.registers} />;
  if (till.staff.length > 0 && !till.person) return <WhoIsIt shop={shop} staff={till.staff} />;
  return null;
}
