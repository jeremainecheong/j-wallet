import type { Location } from "@/lib/merchant/locations";
import type { StaffMember, StaffRules } from "@/lib/merchant/staff";
import { currentTeam, teamApi } from "@/lib/team/api";
import { can } from "@/lib/team/team";
import { HoursView } from "./HoursView";

export async function HoursPanel() {
  const team = await currentTeam();
  const read = <T,>(what: string) => teamApi<T>(`/app/organisations/${team.organisation.id}/${what}?merchant_id=${team.merchantId}`);
  const [staff, locations, rules] = await Promise.all([read<{ data: StaffMember[] }>("staff"), read<{ data: Location[] }>("locations"), read<StaffRules>("staff_settings")]);
  return <HoursView key={team.merchantId} staff={staff.data} locations={locations.data} rules={rules} manage={can(team, "team.manage") || can(team, "location.run")} />;
}
