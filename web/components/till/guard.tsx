import { redirect, unstable_rethrow } from "next/navigation";
import { LoadError } from "@/components/merchant/guard";
import { ApiError } from "@/lib/edge";
import { tillTeam } from "@/lib/till/api";
import type { Team } from "@/lib/team/team";

// Renders a till screen for someone who may open it, and sends everyone else to sign in or to their own pages.
export async function WithTill({ children }: { children: (team: Team) => React.ReactNode | Promise<React.ReactNode> }) {
  try {
    return await children(await tillTeam());
  } catch (error) {
    unstable_rethrow(error);
    if (error instanceof ApiError && error.status === 401) redirect("/sign-in?ended=1");
    return <LoadError error={error} />;
  }
}
