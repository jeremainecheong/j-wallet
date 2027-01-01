import Link from "next/link";
import { Suspense } from "react";
import { ChevronLeft } from "@/components/icons";
import { AcceptDisputeDialog, EvidenceForm } from "@/components/merchant/disputes";
import { WithMerchant } from "@/components/merchant/guard";
import { Headline, Tally } from "@/components/merchant/Stage";
import { Time } from "@/components/Time";
import { StatusBadge } from "@/components/StatusBadge";
import { Button } from "@/components/ui/button";
import { Card, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Skeleton } from "@/components/ui/skeleton";
import { MerchantApiError, merchantApi, type Dispute } from "@/lib/merchant/api";
import { dueIn, respondable } from "@/lib/merchant/disputes";
import { currentTeam } from "@/lib/team/api";
import { can } from "@/lib/team/team";
import { evidenceLabel } from "@/lib/merchant/evidence";
import { restMoney } from "@/lib/merchant/format";
import { disputeMoney, disputeReason, disputeStatus } from "@/lib/merchant/words";
import { cn } from "@/lib/utils";

type Params = Promise<{ id: string }>;

export default function DisputePage({ params }: { params: Params }) {
  return (
    <>
      <Button asChild variant="ghost" size="sm" className="-ml-2 w-fit">
        <Link href="/dashboard/disputes">
          <ChevronLeft /> Disputes
        </Link>
      </Button>
      <Suspense fallback={<Skeleton className="h-96 rounded-[1.75rem]" />}>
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

  const status = dispute.disposition ?? dispute.status;

  return (
    <>
      <Tally aria-label="Dispute">
        <Headline
          as="h1"
          label={`Dispute: ${disputeReason(dispute.reason).toLowerCase()}`}
          value={amount}
          note={
            <span className="flex flex-wrap items-center gap-x-3 gap-y-2">
              <StatusBadge status={status} label={disputeStatus(status)} />
              <span>
                Opened <Time at={dispute.created} />
              </span>
            </span>
          }
        />
        {due && (
          <div className="md:justify-self-end md:text-right">
            <p className={cn("font-display text-[2.1rem] leading-none", due.urgent && "text-destructive")}>{due.label}</p>
            <p className="text-muted-foreground mt-2 text-sm">
              Answer by <Time at={dispute.evidence_details.due_by} />
            </p>
            {open && (
              <div className="mt-4">
                <AcceptDisputeDialog disputeId={dispute.id} amount={amount} />
              </div>
            )}
          </div>
        )}
      </Tally>
      <div className="grid gap-x-14 gap-y-10 xl:grid-cols-[minmax(0,42.5rem)_minmax(0,1fr)]">
        <section aria-labelledby="proof" className="min-w-0">
          <h2 id="proof" className="font-display mb-5 text-2xl">
            {open ? "Your answer" : "What was sent"}
          </h2>
          {open ? (
            <EvidenceForm disputeId={dispute.id} evidence={dispute.evidence} />
          ) : evidence.length > 0 ? (
            <dl className="divide-y border-y">
              {evidence.map(([field, value]) => (
                <div key={field} className="py-4">
                  <dt className="text-muted-foreground text-sm">{evidenceLabel(field)}</dt>
                  <dd className="mt-1 whitespace-pre-wrap">{value}</dd>
                </div>
              ))}
            </dl>
          ) : (
            <p className="text-muted-foreground">{respondable(dispute) ? "No proof yet. Someone who handles disputes can add it." : "No proof was sent."}</p>
          )}
        </section>
        <div className="space-y-10">
          <section aria-labelledby="effect">
            <h2 id="effect" className="text-[1.15rem] font-semibold tracking-tight">
              Effect on your balance
            </h2>
            <p className="text-muted-foreground mt-1 text-sm text-pretty">The amount is set aside while the bank decides. You get it back if you win.</p>
            {dispute.funds_movements.length === 0 ? (
              <p className="mt-4 border-t pt-4">No money has moved yet.</p>
            ) : (
              <ul className="mt-4 divide-y border-y">
                {dispute.funds_movements.map((m, i) => (
                  <li key={i} className="flex justify-between gap-4 py-3">
                    <span>{disputeMoney(m.kind)}</span>
                    <span className="tabular font-semibold">{restMoney(m.amount, dispute.currency)}</span>
                  </li>
                ))}
              </ul>
            )}
          </section>
          <section aria-labelledby="details">
            <h2 id="details" className="text-[1.15rem] font-semibold tracking-tight">
              Details
            </h2>
            <dl className="mt-4 grid gap-3 border-t pt-4">
              <Row label="Answer by"><Time at={dispute.evidence_details.due_by} /></Row>
              <Row label="Proof sent"><Time at={dispute.evidence_details.submitted_at} /></Row>
              <Row label="Closed"><Time at={dispute.closed_at} /></Row>
              {dispute.payment && (
                <Row label="Payment number">
                  <span className="font-mono text-xs break-all">{dispute.payment}</span>
                </Row>
              )}
            </dl>
          </section>
        </div>
      </div>
    </>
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
