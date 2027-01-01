import type { Metadata } from "next";
import Link from "next/link";
import { redirect } from "next/navigation";
import { signOut } from "../actions";
import { ArrowLeft } from "@/components/icons";
import { Soon } from "@/components/shell/Soon";
import { AccountPage, Asking } from "@/components/team/AccountPage";
import { JoinRow, SetUpForm } from "@/components/team/SetUpForms";
import { LeaveForm, SubmitButton } from "@/components/SubmitButton";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import { currentProfile } from "@/lib/team/api";

export const metadata: Metadata = { title: "Set up your business" };

export default function WelcomePage() {
  return (
    <AccountPage picture="open-up">
      <Soon fallback={<Skeleton className="h-96 rounded-[1.75rem]" />}>
        <Welcome />
      </Soon>
    </AccountPage>
  );
}

// Three visits end here: a new account, someone who just joined a team and has
// no name yet, and a member who wants another business.
async function Welcome() {
  const profile = await currentProfile();
  if (!profile) redirect("/sign-in");
  const { user, organisations, invites } = profile;
  const member = organisations.length > 0;
  const nameOnly = member && !user.name;

  return (
    <>
      {!nameOnly && invites.length > 0 && (
        <section aria-labelledby="invites" className="bg-vault mb-10 rounded-[1.75rem] p-5">
          <h2 id="invites" className="mb-4 text-lg font-semibold tracking-tight">
            {invites.length === 1 ? "You have an invite" : "You have invites"}
          </h2>
          <div className="space-y-5">
            {invites.map((invite) => (
              <JoinRow key={invite.id} invite={invite} />
            ))}
          </div>
        </section>
      )}
      <Asking title={nameOnly ? "What should we call you?" : member ? "Add a business" : "Name your shop"}>
        {nameOnly
          ? "Your team sees this name next to what you do."
          : member
            ? "It gets its own orders, balance, keys and team. You will be its owner."
            : "It goes on your stamp card and your receipts. You start in test mode, so nothing here is real money."}
      </Asking>
      <SetUpForm askName={!user.name} askBusiness={!nameOnly} />
      <div className="text-muted-foreground mt-7 flex flex-wrap items-center justify-center gap-x-1 text-sm">
        {member ? (
          <Button asChild variant="link" className="text-foreground">
            <Link href="/dashboard">
              <ArrowLeft /> Back to the dashboard
            </Link>
          </Button>
        ) : (
          <LeaveForm action={signOut} className="flex flex-wrap items-center justify-center">
            <span className="break-all">Signed in as {user.email}.</span>
            <SubmitButton variant="link" className="text-foreground px-1.5">
              Use another email
            </SubmitButton>
          </LeaveForm>
        )}
      </div>
    </>
  );
}
