import type { Metadata } from "next";
import { Suspense } from "react";
import { Records } from "@/components/merchant/Records";
import { Time } from "@/components/Time";
import { WithMerchant } from "@/components/merchant/guard";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { StatusBadge } from "@/components/StatusBadge";
import { Badge } from "@/components/ui/badge";
import { Card, CardContent } from "@/components/ui/card";
import { Skeleton } from "@/components/ui/skeleton";
import { merchantApi, type Dispute, type List } from "@/lib/merchant/api";
import { dueIn, respondable } from "@/lib/merchant/disputes";
import { restMoney } from "@/lib/merchant/format";
import { disputeReason, disputeStatus } from "@/lib/merchant/words";

export const metadata: Metadata = { title: "Disputes" };

export default function DisputesPage() {
  return (
    <>
      <PageHeader
        title="Disputes"
        description="When a buyer asks their bank for the money back. Answer with proof before the deadline, or accept it."
      />
      <Suspense fallback={<Skeleton className="h-72 rounded-xl" />}>
        <WithMerchant>{() => Disputes()}</WithMerchant>
      </Suspense>
    </>
  );
}

async function Disputes() {
  const { data } = await merchantApi<List<Dispute>>("/v1/disputes?limit=100");
  // Ones that still need an answer first, soonest deadline first.
  const disputes = [...data].sort((a, b) => {
    const ra = respondable(a) ? 0 : 1;
    const rb = respondable(b) ? 0 : 1;
    if (ra !== rb) return ra - rb;
    return (a.evidence_details.due_by ?? Infinity) - (b.evidence_details.due_by ?? Infinity);
  });
  if (disputes.length === 0) {
    return (
      <Card>
        <CardContent className="text-muted-foreground py-16 text-center text-sm">No disputes. Long may it last.</CardContent>
      </Card>
    );
  }
  return (
    <Card className="py-0">
      <Records
        what="Dispute"
        whenLabel="Opened"
        rows={disputes.map((d) => {
          const due = dueIn(d);
          return {
            id: d.id,
            href: `/dashboard/disputes/${d.id}`,
            name: disputeReason(d.reason),
            status: due ? (
              <Badge variant={due.urgent ? "destructive" : "warning"}>
                Answer needed, {due.label}
              </Badge>
            ) : (
              <StatusBadge status={d.disposition ?? d.status} label={disputeStatus(d.disposition ?? d.status)} />
            ),
            when: <Time at={d.created} />,
            amount: restMoney(d.amount, d.currency),
          };
        })}
      />
    </Card>
  );
}
