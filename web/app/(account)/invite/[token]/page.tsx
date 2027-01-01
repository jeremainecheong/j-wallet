import type { Metadata } from "next";
import Link from "next/link";
import { ShopMark } from "@/components/brand/ShopMark";
import { Soon } from "@/components/shell/Soon";
import { AccountPage, Asking } from "@/components/team/AccountPage";
import { JoinButton } from "@/components/team/SetUpForms";
import { SignInFlow } from "@/components/team/SignInFlow";
import { Button } from "@/components/ui/button";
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
    <AccountPage picture="handing-over">
      <Soon fallback={<Skeleton className="h-[30rem] rounded-[1.75rem]" />}>
        <InviteCard params={params} />
      </Soon>
    </AccountPage>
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
      <>
        <Asking title={gone ? "This invite no longer works" : "We could not open this invite"}>
          {gone ? "It may have expired, been withdrawn or already been used. Ask the person who invited you to send a new one." : error.message}
        </Asking>
        <Button asChild size="lg" variant="outline">
          <Link href="/sign-in">Go to sign in</Link>
        </Button>
      </>
    );
  }
  const business = invite.organisation_name ?? "the team";
  const role = ROLES.find((r) => r.value === invite.role);
  // The page still works for sign-in when the session cannot be checked.
  const profile = await currentProfile().catch(() => null);
  const signedIn = profile?.user.email === invite.email;

  return (
    <>
      <ShopMark name={business} className="mb-7 size-18 text-4xl" />
      {signedIn ? (
        <>
          <Asking title={`Join ${business}`}>
            <Reason invite={invite} />
          </Asking>
          <JoinButton inviteId={invite.id} business={business} />
        </>
      ) : (
        <SignInFlow title={`Join ${business}`} description={<Reason invite={invite} />} invite={{ id: invite.id, email: invite.email }} submitLabel="Send me a code" />
      )}
      {role && (
        <p className="text-muted-foreground mt-7 text-sm text-pretty">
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
