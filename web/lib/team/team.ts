import type { Invite, Mode, Organisation, Permission, Profile, User } from "./types";

// The signed-in person and the business they are looking at.
export type Team = {
  user: User;
  organisation: Organisation;
  organisations: Organisation[];
  invites: Invite[];
  merchantId: string;
  mode: Mode;
};

// merchantId is the last business this browser opened. It is only a
// preference: when the person no longer has it, the first one they do have
// opens. The API checks access again on every request.
export function pickTeam(profile: Profile, merchantId: string | null): Team | null {
  const { user, organisations, invites } = profile;
  for (const organisation of organisations) {
    if (merchantId && organisation.live_open && organisation.live_merchant === merchantId) {
      return { user, organisation, organisations, invites, merchantId, mode: "live" };
    }
    if (merchantId && organisation.test_merchant === merchantId) {
      return { user, organisation, organisations, invites, merchantId, mode: "test" };
    }
  }
  const organisation = organisations.find((o) => o.test_merchant);
  if (!organisation?.test_merchant) return null;
  return { user, organisation, organisations, invites, merchantId: organisation.test_merchant, mode: "test" };
}

export const can = (team: Team, permission: Permission) => team.organisation.permissions.includes(permission);

// Whoever runs a location sees what its tills took. The API adds up only their own.
export const seesTakings = (team: Team) => can(team, "business.view") || can(team, "location.run");

// Where to go after signing in. Only pages of the dashboard or the till, so a
// crafted link cannot send anyone to another site.
export function safeNext(next: string | null | undefined): string {
  if (!next || !/^\/(dashboard|till)(\/[\w-]+)*$/.test(next)) return "/dashboard";
  return next;
}
