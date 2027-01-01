import type { Metadata } from "next";
import Link from "next/link";
import { ArtIcon } from "@/components/art-icons";
import { Soon } from "@/components/shell/Soon";
import { WithTill } from "@/components/till/guard";
import { PassesList } from "@/components/till/PassesList";
import { TillPage } from "@/components/till/TillPage";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import { can, type Team } from "@/lib/team/team";
import { passesToday } from "@/lib/till/api";

export const metadata: Metadata = { title: "Passes" };

export default function PassesPage() {
  return (
    <TillPage title="Passes used today" description="A customer presses Use on their phone. Check that the number is the same, then hand it over.">
      <Soon fallback={<Skeleton className="h-[28rem] rounded-[1.75rem]" />}>
        <WithTill>{Passes}</WithTill>
      </Soon>
    </TillPage>
  );
}

async function Passes(team: Team) {
  const passes = await passesToday(team.merchantId);
  if (passes.offered || passes.uses.length > 0) return <PassesList shop={team.merchantId} first={passes} sells={can(team, "till.sell")} />;
  return (
    <div className="flex flex-col items-center px-6 py-14 text-center">
      <ArtIcon name="card" className="mb-5 size-40" />
      <h2 className="font-display text-[2.1rem] leading-[0.95]">Sell a pass</h2>
      <p className="text-muted-foreground mt-2 max-w-sm text-pretty">Make a subscription that includes something, such as eight classes a month. Members use it here with one tap on their phone.</p>
      {can(team, "payments.manage") && (
        <Button asChild className="mt-5">
          <Link href="/dashboard/subscriptions">Open subscriptions</Link>
        </Button>
      )}
    </div>
  );
}
