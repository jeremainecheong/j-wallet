import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { Suspense } from "react";
import { DataError, Empty, JsonDetails, Loading, StatusPill } from "@/components/ops/parts";
import { opsQuery } from "@/lib/ops/client";
import { formatMoney, formatTime, humanize, isUuid } from "@/lib/ops/format";
import { DISPUTE_DETAIL, type DisputeDetail } from "@/lib/ops/queries";
import styles from "../../ops.module.css";

export const metadata: Metadata = { title: "Dispute" };

type Params = Promise<{ id: string }>;

export default function DisputePage({ params }: { params: Params }) {
  return (
    <>
      <p>
        <Link href="/disputes">← Disputes</Link>
      </p>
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
      <h1 className={styles.pageTitle}>
        <span className={styles.mono} style={{ fontSize: "inherit" }}>
          {dispute.stripeDisputeId}
        </span>
      </h1>
      <p className={styles.lead}>
        <StatusPill status={dispute.status} /> {formatMoney(dispute.amountMinor, dispute.currency)} ·{" "}
        {humanize(dispute.reason)}
      </p>

      <section className={styles.section}>
        <dl className={styles.dl}>
          <dt>Disposition</dt>
          <dd>{dispute.disposition ? humanize(dispute.disposition) : "Not closed"}</dd>
          <dt>Evidence due</dt>
          <dd>{formatTime(dispute.evidenceDueBy)}</dd>
          <dt>Evidence submitted</dt>
          <dd>{formatTime(dispute.evidenceSubmittedAt)}</dd>
          <dt>Opened</dt>
          <dd>{formatTime(dispute.openedAt)}</dd>
          <dt>Closed</dt>
          <dd>{formatTime(dispute.closedAt)}</dd>
          <dt>Payment</dt>
          <dd className={styles.mono}>
            {dispute.paymentId ? <Link href={`/ledger?q=${dispute.paymentId}`}>{dispute.paymentId}</Link> : "unmatched"}
          </dd>
          <dt>Merchant</dt>
          <dd className={styles.mono}>{dispute.merchantId ?? "unmatched"}</dd>
          <dt>Stripe charge</dt>
          <dd className={styles.mono}>{dispute.stripeChargeId ?? "—"}</dd>
          <dt>Stripe payment intent</dt>
          <dd className={styles.mono}>{dispute.stripePaymentIntentId ?? "—"}</dd>
          <dt>Ledger</dt>
          <dd>
            <Link href={`/ledger?q=dispute:${dispute.id}`}>Journals for this dispute</Link>
          </dd>
        </dl>
      </section>

      <section className={styles.section}>
        <h2 className={styles.sectionTitle}>Money movements</h2>
        {dispute.movements.length === 0 ? (
          <Empty>No money has moved for this dispute yet.</Empty>
        ) : (
          <div className={styles.tableWrap}>
            <table className={styles.table}>
              <thead>
                <tr>
                  <th>When</th>
                  <th>Kind</th>
                  <th className={styles.num}>Amount</th>
                  <th>Journal</th>
                </tr>
              </thead>
              <tbody>
                {dispute.movements.map((m) => (
                  <tr key={m.id}>
                    <td>{formatTime(m.createdAt)}</td>
                    <td>{humanize(m.kind)}</td>
                    <td className={styles.num}>{formatMoney(m.amountMinor, m.currency)}</td>
                    <td className={styles.mono}>
                      {m.journalId ? <Link href={`/ledger?q=${m.journalId}`}>{m.journalId}</Link> : "—"}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </section>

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
                    {e.fromStatus ? `${humanize(e.fromStatus)} → ` : ""}
                    {humanize(e.toStatus)}
                  </span>
                )}
                <div className={styles.muted}>
                  {formatTime(e.createdAt)}
                  {e.actor ? ` · ${e.actor}` : ""}
                  {e.stripeEventId ? ` · ${e.stripeEventId}` : ""}
                </div>
                {e.detail != null && <JsonDetails value={e.detail} />}
              </li>
            ))}
          </ol>
        )}
      </section>

      <section className={styles.section}>
        <h2 className={styles.sectionTitle}>Evidence</h2>
        <JsonDetails value={dispute.evidence} label="Evidence fields" />
      </section>
    </>
  );
}
