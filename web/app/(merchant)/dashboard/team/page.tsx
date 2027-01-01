import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { Coin } from "@/components/brand/Coin";
import { Clock } from "@/components/icons";
import { WithMerchant } from "@/components/merchant/guard";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { Can } from "@/components/team/Can";
import { InviteDialog, LeaveDialog, MemberDialog, PendingInviteActions } from "@/components/team/members";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Skeleton } from "@/components/ui/skeleton";
import { currentTeam, currentTeamOrNull, teamApi } from "@/lib/team/api";
import type { Location } from "@/lib/merchant/locations";
import { ago, plural, nowUnix, until } from "@/lib/team/format";
import { mayManage, placesText, roleLabel } from "@/lib/team/roles";
import { can, type Team } from "@/lib/team/team";
import type { Invite, Member } from "@/lib/team/types";

export const metadata: Metadata = { title: "Team" };

export default function TeamPage() {
  return (
    <>
      <PageHeader
        title="Team"
        description="Who can see and run this business. Each person signs in with their own email, and their role decides what they can change."
        actions={
          <Can permission="team.manage">
            <Button asChild variant="outline">
              <Link href="/dashboard/team/history">
                <Clock /> History
              </Link>
            </Button>
            <InviteButton />
          </Can>
        }
      />
      <Suspense fallback={<Skeleton className="h-96 rounded-2xl" />}>
        <WithMerchant>{() => Members()}</WithMerchant>
      </Suspense>
    </>
  );
}

async function InviteButton() {
  const team = await currentTeamOrNull();
  return team && <InviteDialog managesOwners={can(team, "owners.manage")} locations={await shopLocations(team)} />;
}

// Without them the team still shows; only where somebody works is missing.
const shopLocations = async (team: Team): Promise<Location[]> =>
  teamApi<{ data: Location[] }>(`/app/organisations/${team.organisation.id}/locations?merchant_id=${team.merchantId}`).then(
    ({ data }) => data,
    () => [],
  );

async function Members() {
  const team = await currentTeam();
  const { organisation, user } = team;
  const [{ members, invites }, locations] = await Promise.all([
    teamApi<{ members: Member[]; invites: Invite[] }>(`/app/organisations/${organisation.id}/team`),
    shopLocations(team),
  ]);
  const manage = can(team, "team.manage");
  const managesOwners = can(team, "owners.manage");
  const now = nowUnix();

  return (
    <div className="space-y-6">
      <Card className="gap-2 pb-2">
        <CardHeader>
          <CardTitle>{plural(members.length, "member")}</CardTitle>
        </CardHeader>
        <ul className="divide-y">
          {members.map((member) => {
            const self = member.id === user.id;
            const places = placesText(member, locations);
            return (
              <li key={member.id} className="flex items-center gap-4 px-6 py-4 big-text:flex-wrap">
                <Coin name={member.name || member.email} />
                <div className="min-w-0 flex-1 big-text:basis-3/5">
                  <p className="flex items-center gap-2 font-medium">
                    <span className="truncate">{member.name || member.email}</span>
                    {self && <Badge variant="secondary">You</Badge>}
                  </p>
                  <p className="text-muted-foreground truncate text-sm">
                    <span className="sm:hidden">{[roleLabel(member.role), places].filter(Boolean).join(", ")}, </span>
                    {member.name ? member.email : "no name yet"}
                  </p>
                </div>
                <div className="hidden w-40 text-sm sm:block">
                  <p>{roleLabel(member.role)}</p>
                  {places && <p className="text-muted-foreground text-xs break-words">{places}</p>}
                  <p className="text-muted-foreground text-xs">Signed in {ago(member.last_sign_in, now).toLowerCase()}</p>
                </div>
                <div className="flex justify-end sm:w-24">
                  {self ? (
                    members.length > 1 && <LeaveDialog business={organisation.name} />
                  ) : (
                    manage && mayManage(managesOwners, member.role) && <MemberDialog member={member} managesOwners={managesOwners} locations={locations} />
                  )}
                </div>
              </li>
            );
          })}
        </ul>
      </Card>
      {invites.length > 0 && (
        <Card className="gap-2 pb-2">
          <CardHeader>
            <CardTitle>Waiting to join</CardTitle>
            <CardDescription>They have an invite but have not signed in yet.</CardDescription>
          </CardHeader>
          <ul className="divide-y">
            {invites.map((invite) => (
              <li key={invite.id} className="flex flex-col gap-3 px-6 py-4 sm:flex-row sm:items-center sm:gap-4">
                <div className="min-w-0 flex-1">
                  <p className="truncate font-medium">{invite.email}</p>
                  <p className="text-muted-foreground text-sm">
                    {[roleLabel(invite.role), placesText(invite, locations)].filter(Boolean).join(", ")}. Expires {until(invite.expires_at, now)}.
                  </p>
                </div>
                {manage && mayManage(managesOwners, invite.role) && <PendingInviteActions invite={invite} />}
              </li>
            ))}
          </ul>
        </Card>
      )}
      {members.length === 1 && invites.length === 0 && manage && (
        <Card>
          <CardContent className="text-muted-foreground py-8 text-center text-sm text-pretty">
            It is just you for now. Invite a developer to connect your site, or a teammate to handle refunds.
          </CardContent>
        </Card>
      )}
    </div>
  );
}
