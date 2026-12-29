import { signOut } from "@/app/(account)/actions";
import { LogOut } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { currentTeamOrNull } from "@/lib/team/api";
import { BusinessMenu } from "./BusinessMenu";

export async function TeamMenu({ compact }: { compact?: boolean }) {
  const team = await currentTeamOrNull();
  if (team) return <BusinessMenu team={team} compact={compact} />;
  // jwallet did not answer: signing out still has to work.
  return (
    <form action={signOut}>
      <Button type="submit" variant="ghost" size={compact ? "icon" : "sm"} aria-label="Sign out">
        <LogOut /> {!compact && "Sign out"}
      </Button>
    </form>
  );
}
