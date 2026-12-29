import type { Metadata } from "next";
import Link from "next/link";
import { redirect } from "next/navigation";
import { Suspense } from "react";
import { signOut } from "../actions";
import { ArrowLeft } from "@/components/icons";
import { JoinRow, SetUpForm } from "@/components/team/SetUpForms";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Skeleton } from "@/components/ui/skeleton";
import { currentProfile } from "@/lib/team/api";

export const metadata: Metadata = { title: "Set up your business" };

export default function WelcomePage() {
  return (
    <Suspense fallback={<Skeleton className="h-96 rounded-xl bg-white/10" />}>
      <Welcome />
    </Suspense>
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
        <Card>
          <CardHeader>
            <CardTitle>
              <h2>{invites.length === 1 ? "You have an invite" : "You have invites"}</h2>
            </CardTitle>
          </CardHeader>
          <CardContent className="space-y-5">
            {invites.map((invite) => (
              <JoinRow key={invite.id} invite={invite} />
            ))}
          </CardContent>
        </Card>
      )}
      <Card>
        <CardHeader>
          <CardTitle className="font-display text-2xl">
            <h1>{nameOnly ? "What should we call you?" : member ? "Add a business" : "Name your shop"}</h1>
          </CardTitle>
          <CardDescription className="text-pretty">
            {nameOnly
              ? "Your team sees this name next to what you do."
              : member
                ? "It gets its own orders, balance, keys and team. You will be its owner."
                : "It goes on your stamp card and your receipts. You start in test mode, so nothing here is real money."}
          </CardDescription>
        </CardHeader>
        <CardContent>
          <SetUpForm askName={!user.name} askBusiness={!nameOnly} />
        </CardContent>
      </Card>
      <div className="text-vault-muted flex flex-wrap items-center justify-center gap-x-1 text-sm">
        {member ? (
          <Button asChild variant="link" className="text-vault-foreground">
            <Link href="/dashboard">
              <ArrowLeft /> Back to the dashboard
            </Link>
          </Button>
        ) : (
          <form action={signOut} className="flex flex-wrap items-center justify-center">
            <span className="break-all">Signed in as {user.email}.</span>
            <Button type="submit" variant="link" className="text-vault-foreground px-1.5">
              Use another email
            </Button>
          </form>
        )}
      </div>
    </>
  );
}
