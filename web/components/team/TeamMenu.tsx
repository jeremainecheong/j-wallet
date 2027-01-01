import { signOut } from "@/app/(account)/actions";
import { LogOut } from "@/components/icons";
import { LeaveForm, SubmitButton } from "@/components/SubmitButton";
import { currentTeamOrNull } from "@/lib/team/api";
import { BusinessMenu } from "./BusinessMenu";

export async function TeamMenu({ compact }: { compact?: boolean }) {
  const team = await currentTeamOrNull();
  if (team) return <BusinessMenu team={team} compact={compact} />;
  // jwallet did not answer: signing out still has to work.
  return (
    <LeaveForm action={signOut}>
      <SubmitButton variant="ghost" size={compact ? "icon" : "sm"} aria-label="Sign out" icon={<LogOut />}>
        {!compact && "Sign out"}
      </SubmitButton>
    </LeaveForm>
  );
}
