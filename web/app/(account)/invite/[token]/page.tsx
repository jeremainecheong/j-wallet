import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { BigCoin } from "@/components/brand/Coin";
import { JoinButton } from "@/components/team/SetUpForms";
import { SignInFlow } from "@/components/team/SignInFlow";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Skeleton } from "@/components/ui/skeleton";
import { ApiError } from "@/lib/edge";
import { currentProfile, publicApi } from "@/lib/team/api";
import { ROLES, roleLabel } from "@/lib/team/roles";
import type { Invite } from "@/lib/team/types";

// The address holds the invite's secret, so it is not passed on to other sites.
export const metadata: Metadata = { title: "Join your team", robots: { index: false }, referrer: "no-referrer" };

type Params = Promise<{ token: string }>;

export default function InvitePage({ params }: { params: Params }) {
  return (
    <Suspense fallback={<Skeleton className="h-[30rem] rounded-xl bg-white/10" />}>
      <InviteCard params={params} />
    </Suspense>
  );
}

async function InviteCard({ params }: { params: Params }) {
  const { token } = await params;
  let invite: Invite;
  try {
    invite = await publicApi<Invite>("/app/invites/preview", { token });
  } catch (error) {
    if (!(error instanceof ApiError)) throw error;
    const gone = error.status === 404;
    return (
      <Card>
        <CardHeader>
          <CardTitle className="font-display text-2xl">
            <h1>{gone ? "This invite no longer works" : "We could not open this invite"}</h1>
          </CardTitle>
          <CardDescription>
            {gone ? "It may have expired, been withdrawn or already been used. Ask the person who invited you to send a new one." : error.message}
          </CardDescription>
        </CardHeader>
        <CardContent>
          <Button asChild variant="outline">
            <Link href="/sign-in">Go to sign in</Link>
          </Button>
        </CardContent>
      </Card>
    );
  }
  const business = invite.organisation_name ?? "the team";
  const role = ROLES.find((r) => r.value === invite.role);
  // The page still works for sign-in when the session cannot be checked.
  const profile = await currentProfile().catch(() => null);
  const signedIn = profile?.user.email === invite.email;

  return (
    <>
      <div className="@container mx-auto w-40">
        <BigCoin name={business} className="w-full" />
      </div>
      {signedIn ? (
        <Card>
          <CardHeader>
            <CardTitle className="font-display text-2xl">
              <h1>Join {business}</h1>
            </CardTitle>
            <CardDescription>
              <Reason invite={invite} />
            </CardDescription>
          </CardHeader>
          <CardContent>
            <JoinButton inviteId={invite.id} business={business} />
          </CardContent>
        </Card>
      ) : (
        <SignInFlow title={`Join ${business}`} description={<Reason invite={invite} />} invite={{ id: invite.id, email: invite.email }} submitLabel="Send me a code" />
      )}
      {role && (
        <p className="text-vault-muted text-center text-sm">
          {role.label}: {role.description}
        </p>
      )}
    </>
  );
}

function Reason({ invite }: { invite: Invite }) {
  const as = roleLabel(invite.role).toLowerCase();
  return (
    <>
      {invite.inviter ?? "Your team"} invited you to join as {/^[aeiou]/.test(as) ? "an" : "a"} {as}.
    </>
  );
}
