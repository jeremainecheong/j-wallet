import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { ArrowRight } from "@/components/icons";
import { WithMerchant } from "@/components/merchant/guard";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { StatusBadge, statusLabel } from "@/components/StatusBadge";
import { Badge } from "@/components/ui/badge";
import { Card, CardContent } from "@/components/ui/card";
import { Skeleton } from "@/components/ui/skeleton";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { merchantApi, type Dispute, type List } from "@/lib/merchant/api";
import { dueIn, respondable } from "@/lib/merchant/disputes";
import { restMoney, unixTime } from "@/lib/merchant/format";

export const metadata: Metadata = { title: "Disputes" };

export default function DisputesPage() {
  return (
    <>
      <PageHeader
        title="Disputes"
        description="Chargebacks your buyers opened with their bank. Respond with evidence before the deadline, or accept."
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
      <Table>
        <TableHeader>
          <TableRow>
            <TableHead className="pl-6">Amount</TableHead>
            <TableHead>Status</TableHead>
            <TableHead>Reason</TableHead>
            <TableHead>Respond by</TableHead>
            <TableHead className="hidden md:table-cell">Opened</TableHead>
            <TableHead className="w-10" />
          </TableRow>
        </TableHeader>
        <TableBody>
          {disputes.map((d) => {
            const due = dueIn(d);
            return (
              <TableRow key={d.id} className="group">
                <TableCell className="tabular pl-6 font-medium">
                  <Link href={`/dashboard/disputes/${d.id}`} className="hover:underline">
                    {restMoney(d.amount, d.currency)}
                  </Link>
                </TableCell>
                <TableCell>
                  <StatusBadge status={d.disposition ?? d.status} />
                </TableCell>
                <TableCell className="text-muted-foreground">{statusLabel(d.reason)}</TableCell>
                <TableCell>
                  {due ? <Badge variant={due.urgent ? "destructive" : "outline"}>{due.label}</Badge> : <span className="text-muted-foreground">—</span>}
                </TableCell>
                <TableCell className="text-muted-foreground hidden md:table-cell">{unixTime(d.created)}</TableCell>
                <TableCell>
                  <Link href={`/dashboard/disputes/${d.id}`} aria-label="Open dispute">
                    <ArrowRight className="text-muted-foreground size-4 transition-transform group-hover:translate-x-0.5" />
                  </Link>
                </TableCell>
              </TableRow>
            );
          })}
        </TableBody>
      </Table>
    </Card>
  );
}
