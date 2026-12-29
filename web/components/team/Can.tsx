import { Suspense } from "react";
import { currentTeamOrNull } from "@/lib/team/api";
import { can } from "@/lib/team/team";
import type { Permission } from "@/lib/team/types";

// Shows its children to people whose role allows the action. This only tidies
// the page: the API checks the role again on every change.
export function Can({ permission, children }: { permission: Permission; children: React.ReactNode }) {
  return (
    <Suspense fallback={null}>
      <Allowed permission={permission}>{children}</Allowed>
    </Suspense>
  );
}

async function Allowed({ permission, children }: { permission: Permission; children: React.ReactNode }) {
  const team = await currentTeamOrNull();
  return team && can(team, permission) ? children : null;
}
