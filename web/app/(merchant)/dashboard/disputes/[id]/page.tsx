import Link from "next/link";
import { Suspense } from "react";
import { ChevronLeft } from "@/components/icons";
import { AcceptDisputeDialog, EvidenceForm } from "@/components/merchant/disputes";
import { WithMerchant } from "@/components/merchant/guard";
import { Time } from "@/components/Time";
import { StatusBadge } from "@/components/StatusBadge";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Skeleton } from "@/components/ui/skeleton";
import { MerchantApiError, merchantApi, type Dispute } from "@/lib/merchant/api";
import { dueIn, respondable } from "@/lib/merchant/disputes";
import { currentTeam } from "@/lib/team/api";
import { can } from "@/lib/team/team";
import { evidenceLabel } from "@/lib/merchant/evidence";
import { restMoney } from "@/lib/merchant/format";
import { disputeMoney, disputeReason, disputeStatus } from "@/lib/merchant/words";

type Params = Promise<{ id: string }>;

export default function DisputePage({ params }: { params: Params }) {
  return (
    <>
      <Button asChild variant="ghost" size="sm" className="-ml-2 w-fit">
        <Link href="/dashboard/disputes">
          <ChevronLeft /> Disputes
        </Link>
      </Button>
      <Suspense fallback={<Skeleton className="h-96 rounded-xl" />}>
        <WithMerchant>{() => Detail({ params })}</WithMerchant>
      </Suspense>
    </>
  );
}

async function Detail({ params }: { params: Params }) {
  const { id } = await params;
  let dispute: Dispute;
  try {
    dispute = await merchantApi<Dispute>(`/v1/disputes/${encodeURIComponent(id)}`);
  } catch (error) {
    if (!(error instanceof MerchantApiError && error.status === 404)) throw error;
    return (
      <Card>
        <CardHeader>
          <CardTitle>
            <h1>Dispute not found</h1>
          </CardTitle>
          <CardDescription>This business has no such dispute. Check the link, or look for it in your disputes.</CardDescription>
        </CardHeader>
      </Card>
    );
  }
  const open = respondable(dispute) && can(await currentTeam(), "payments.manage");
  const due = dueIn(dispute);
  const amount = restMoney(dispute.amount, dispute.currency);
  const evidence = Object.entries(dispute.evidence);

  return (
    <div className="grid gap-6 lg:grid-cols-[minmax(0,1fr)_20rem]">
      <div className="min-w-0 space-y-6">
        <Card>
          <CardHeader>
            <CardTitle className="space-y-2">
              <h1 className="text-muted-foreground text-sm font-normal">Dispute: {disputeReason(dispute.reason).toLowerCase()}</h1>
              <p className="tabular flex flex-wrap items-center gap-3 text-3xl font-semibold">
                {amount} <StatusBadge status={dispute.disposition ?? dispute.status} label={disputeStatus(dispute.disposition ?? dispute.status)} />
                {due && <Badge variant={due.urgent ? "destructive" : "outline"}>{due.label}</Badge>}
              </p>
            </CardTitle>
            {open && (
              <CardAction>
                <AcceptDisputeDialog disputeId={dispute.id} amount={amount} />
              </CardAction>
            )}
          </CardHeader>
          <CardContent>
            {open ? (
              <EvidenceForm disputeId={dispute.id} evidence={dispute.evidence} />
            ) : evidence.length > 0 ? (
              <dl className="grid gap-4 text-sm">
                {evidence.map(([field, value]) => (
                  <div key={field} className="space-y-1">
                    <dt className="text-muted-foreground text-xs">{evidenceLabel(field)}</dt>
                    <dd className="whitespace-pre-wrap">{value}</dd>
                  </div>
                ))}
              </dl>
            ) : (
              <p className="text-muted-foreground text-sm">{respondable(dispute) ? "No proof yet. Someone who handles disputes can add it." : "No proof was sent."}</p>
            )}
          </CardContent>
        </Card>
      </div>
      <div className="space-y-6">
        <Card>
          <CardHeader>
            <CardTitle className="text-base">
              <h2>Details</h2>
            </CardTitle>
          </CardHeader>
          <CardContent>
            <dl className="grid gap-3 text-sm">
              <Row label="Answer by"><Time at={dispute.evidence_details.due_by} /></Row>
              <Row label="Proof sent"><Time at={dispute.evidence_details.submitted_at} /></Row>
              <Row label="Opened"><Time at={dispute.created} /></Row>
              <Row label="Closed"><Time at={dispute.closed_at} /></Row>
              {dispute.payment && (
                <Row label="Payment number">
                  <span className="font-mono text-xs break-all">{dispute.payment}</span>
                </Row>
              )}
            </dl>
          </CardContent>
        </Card>
        <Card>
          <CardHeader>
            <CardTitle className="text-base">
              <h2>Effect on your balance</h2>
            </CardTitle>
            <CardDescription>The amount is set aside while the bank decides. You get it back if you win.</CardDescription>
          </CardHeader>
          <CardContent>
            {dispute.funds_movements.length === 0 ? (
              <p className="text-muted-foreground text-sm">No money has moved yet.</p>
            ) : (
              <ul className="divide-y text-sm">
                {dispute.funds_movements.map((m, i) => (
                  <li key={i} className="flex justify-between gap-4 py-2">
                    <span>{disputeMoney(m.kind)}</span>
                    <span className="tabular">{restMoney(m.amount, dispute.currency)}</span>
                  </li>
                ))}
              </ul>
            )}
          </CardContent>
        </Card>
      </div>
    </div>
  );
}

function Row({ label, children }: { label: string; children: React.ReactNode }) {
  return (
    <div className="flex items-start justify-between gap-4">
      <dt className="text-muted-foreground">{label}</dt>
      <dd className="text-right">{children}</dd>
    </div>
  );
}
