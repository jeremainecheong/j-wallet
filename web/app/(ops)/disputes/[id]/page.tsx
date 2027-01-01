import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { Suspense } from "react";
import { Back, DataError, Empty, FactsAndDecision, JsonDetails, Loading, OpsHead } from "@/components/ops/parts";
import { StatusBadge } from "@/components/StatusBadge";
import { Button } from "@/components/ui/button";
import { disputeMoney, disputeReason, disputeStatus } from "@/lib/merchant/words";
import { customerPath } from "@/lib/ops/customers";
import { opsQuery } from "@/lib/ops/client";
import { formatMoney, formatTime, humanize, isUuid } from "@/lib/ops/format";
import { DISPUTE_DETAIL, type DisputeDetail } from "@/lib/ops/queries";
import { ui as styles } from "@/components/ops/ui";

export const metadata: Metadata = { title: "Dispute" };

type Params = Promise<{ id: string }>;

export default function DisputePage({ params }: { params: Params }) {
  return (
    <>
      <Back href="/disputes">Disputes</Back>
      <Suspense fallback={<Loading />}>
        <DisputeContent params={params} />
      </Suspense>
    </>
  );
}

async function DisputeContent({ params }: { params: Params }) {
  const { id } = await params;
  if (!isUuid(id)) notFound();

  let dispute: DisputeDetail | null;
  try {
    dispute = (await opsQuery<{ dispute: DisputeDetail | null }>(DISPUTE_DETAIL, { id })).dispute;
  } catch (error) {
    return <DataError error={error} />;
  }
  if (!dispute) notFound();

  return (
    <>
      <OpsHead title={`${formatMoney(dispute.amountMinor, dispute.currency)} at ${dispute.merchantName ?? "a shop we have not matched yet"}`}>
        <span className="flex flex-wrap items-center gap-2">
          <StatusBadge status={dispute.status} label={disputeStatus(dispute.disposition ?? dispute.status, "staff")} />
          {disputeReason(dispute.reason ?? "general")}
        </span>
      </OpsHead>

      <FactsAndDecision
        label="Where it stands"
        decision={
          <>
            <h2 className={styles.sectionTitle}>Where it stands</h2>
            <dl className={`${styles.dl} sm:grid-cols-[7rem_1fr]!`}>
              <dt>Answer due</dt>
              <dd>{formatTime(dispute.evidenceDueBy)}</dd>
              <dt>Answer sent</dt>
              <dd>{dispute.evidenceSubmittedAt ? formatTime(dispute.evidenceSubmittedAt) : "Not yet"}</dd>
              <dt>Opened</dt>
              <dd>{formatTime(dispute.openedAt)}</dd>
              <dt>Closed</dt>
              <dd>{dispute.closedAt ? formatTime(dispute.closedAt) : "Still open"}</dd>
            </dl>
            <p className="flex flex-wrap gap-2">
              {dispute.merchantId && (
                <Button asChild variant="outline" size="sm">
                  <Link href={customerPath("merchant", dispute.merchantId)}>Open the shop</Link>
                </Button>
              )}
              <Button asChild variant="outline" size="sm">
                <Link href={`/ledger?q=dispute:${dispute.id}`}>See it in the ledger</Link>
              </Button>
            </p>
            <div className="border-t pt-5">
              <h3 className="mb-2 text-sm font-medium">What the shop answered</h3>
              <JsonDetails value={dispute.evidence} label="Show the answer" />
            </div>
          </>
        }
        first={
          <section className={styles.section}>
            <h2 className={styles.sectionTitle}>Where the money went</h2>
            {dispute.movements.length === 0 ? (
              <Empty>No money has moved for this dispute yet.</Empty>
            ) : (
              <ul className="divide-y text-sm">
                {dispute.movements.map((m) => (
                  <li key={m.id} className="flex items-baseline justify-between gap-4 py-3">
                    <span className="min-w-0">
                      {m.journalId ? <Link href={`/ledger?q=${m.journalId}`} className="underline underline-offset-4">{disputeMoney(m.kind, "staff")}</Link> : disputeMoney(m.kind, "staff")}
                      <span className="text-muted-foreground mt-1 block text-xs">{formatTime(m.createdAt)}</span>
                    </span>
                    <span className="tabular shrink-0 font-medium">{formatMoney(m.amountMinor, m.currency)}</span>
                  </li>
                ))}
              </ul>
            )}
          </section>
        }
      >
        <section className={styles.section}>
          <h2 className={styles.sectionTitle}>Timeline</h2>
          {dispute.events.length === 0 ? (
            <Empty>No events recorded.</Empty>
          ) : (
            <ol className={styles.timeline}>
              {dispute.events.map((e) => (
                <li key={e.id}>
                  <strong>{humanize(e.kind)}</strong>{" "}
                  {e.toStatus && (
                    <span className={styles.muted}>
                      {e.fromStatus && e.fromStatus !== e.toStatus ? `${humanize(e.fromStatus)} to ` : ""}
                      {humanize(e.toStatus).toLowerCase()}
                    </span>
                  )}
                  <div className={`${styles.muted} break-words`}>
                    {formatTime(e.createdAt)}
                    {e.actor ? `, ${e.actor}` : ""}
                    {e.stripeEventId ? `, ${e.stripeEventId}` : ""}
                  </div>
                  {e.detail != null && <JsonDetails value={e.detail} />}
                </li>
              ))}
            </ol>
          )}
        </section>

        <section className={styles.section}>
          <h2 className={styles.sectionTitle}>Numbers</h2>
          <dl className={styles.dl}>
            <dt>Payment</dt>
            <dd className={styles.mono}>{dispute.paymentId ? <Link href={`/ledger?q=${dispute.paymentId}`}>{dispute.paymentId}</Link> : "unmatched"}</dd>
            <dt>Shop</dt>
            <dd className={styles.mono}>{dispute.merchantId ?? "unmatched"}</dd>
            <dt>Stripe dispute</dt>
            <dd className={styles.mono}>{dispute.stripeDisputeId}</dd>
            <dt>Stripe charge</dt>
            <dd className={styles.mono}>{dispute.stripeChargeId ?? "None"}</dd>
            <dt>Stripe payment intent</dt>
            <dd className={styles.mono}>{dispute.stripePaymentIntentId ?? "None"}</dd>
          </dl>
        </section>
      </FactsAndDecision>
    </>
  );
}
