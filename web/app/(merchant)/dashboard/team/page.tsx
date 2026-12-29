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
import { ago, plural, nowUnix, until } from "@/lib/team/format";
import { mayManage, roleLabel } from "@/lib/team/roles";
import { can } from "@/lib/team/team";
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
  return team && <InviteDialog actorRole={team.organisation.role} />;
}

async function Members() {
  const team = await currentTeam();
  const { organisation, user } = team;
  const { members, invites } = await teamApi<{ members: Member[]; invites: Invite[] }>(`/app/organisations/${organisation.id}/team`);
  const manage = can(team, "team.manage");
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
            return (
              <li key={member.id} className="flex items-center gap-4 px-6 py-4 big-text:flex-wrap">
                <Coin name={member.name || member.email} />
                <div className="min-w-0 flex-1 big-text:basis-3/5">
                  <p className="flex items-center gap-2 font-medium">
                    <span className="truncate">{member.name || member.email}</span>
                    {self && <Badge variant="secondary">You</Badge>}
                  </p>
                  <p className="text-muted-foreground truncate text-sm">
                    <span className="sm:hidden">{roleLabel(member.role)}, </span>
                    {member.name ? member.email : "no name yet"}
                  </p>
                </div>
                <div className="hidden w-40 text-sm sm:block">
                  <p>{roleLabel(member.role)}</p>
                  <p className="text-muted-foreground text-xs">Signed in {ago(member.last_sign_in, now).toLowerCase()}</p>
                </div>
                <div className="flex justify-end sm:w-24">
                  {self ? (
                    members.length > 1 && <LeaveDialog business={organisation.name} />
                  ) : (
                    manage && mayManage(organisation.role, member.role) && <MemberDialog member={member} actorRole={organisation.role} />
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
                    {roleLabel(invite.role)}. Expires {until(invite.expires_at, now)}.
                  </p>
                </div>
                {manage && mayManage(organisation.role, invite.role) && <PendingInviteActions invite={invite} />}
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
