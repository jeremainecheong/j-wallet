import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { Suspense } from "react";
import { Back, DataError, Empty, FactsAndDecision, Loading, OpsHead } from "@/components/ops/parts";
import { DecideReview } from "@/components/ops/DecideReview";
import { ui as styles } from "@/components/ops/ui";
import { StatusBadge } from "@/components/StatusBadge";
import { opsQuery } from "@/lib/ops/client";
import { customerPath } from "@/lib/ops/customers";
import { formatMoney, formatTime, isUuid } from "@/lib/ops/format";
import type { Operator } from "@/lib/ops/queries";
import { ACTIONS, OPERATIONS, RISK_REVIEW, SIGNALS, STATUSES, showSignal, type RiskCheck, type RiskReview } from "@/lib/ops/risk";

export const metadata: Metadata = { title: "Fraud review" };

type Params = Promise<{ id: string }>;

export default function ReviewPage({ params }: { params: Params }) {
  return (
    <>
      <Back href="/risk">Fraud</Back>
      <Suspense fallback={<Loading />}>
        <ReviewContent params={params} />
      </Suspense>
    </>
  );
}

async function ReviewContent({ params }: { params: Params }) {
  const { id } = await params;
  if (!isUuid(id)) notFound();
  let data: { operator: Pick<Operator, "role">; riskReview: RiskReview | null };
  try {
    data = await opsQuery(RISK_REVIEW, { id });
  } catch (error) {
    return <DataError error={error} />;
  }
  const review = data.riskReview;
  if (!review) notFound();

  return (
    <>
      <OpsHead
        title={
          <>
            {OPERATIONS[review.operation]} of {formatMoney(review.amountMinor, review.currency)}
            {review.merchantName && (review.operation === "payout" ? ` to ${review.merchantName}` : ` at ${review.merchantName}`)}
          </>
        }
      >
        <span className="flex flex-wrap items-center gap-2">
          <StatusBadge status={review.status === "OPEN" ? "pending" : review.status} label={STATUSES[review.status]} />
          Since {formatTime(review.createdAt)}
          {review.tries > 1 && `, tried ${review.tries} times`}
        </span>
      </OpsHead>

      <FactsAndDecision
        label="Your decision"
        decision={<Decision review={review} mayDecide={data.operator.role !== "VIEWER"} />}
        first={
          <section className={styles.section}>
            <h2 className={styles.sectionTitle}>Why somebody should look</h2>
            <ul className="divide-y text-sm">
              {review.reasons.map((reason) => (
                <li key={reason.rule} className="flex items-baseline justify-between gap-4 py-3">
                  <span className="min-w-0 text-base text-pretty">{reason.text}</span>
                  <span className="tabular text-muted-foreground shrink-0">{reason.points} points</span>
                </li>
              ))}
            </ul>
            <p className={styles.muted}>Score {review.score} of 100. From 60 a person looks.</p>
          </section>
        }
      >
        <Facts review={review} />
        <section className={styles.section}>
          <h2 className={styles.sectionTitle}>{review.operation === "payout" ? "What the shop sold before" : "What this customer did before"}</h2>
          {review.earlier.length === 0 ? <Empty>Nothing on record.</Empty> : <Earlier checks={review.earlier} />}
        </section>
      </FactsAndDecision>
    </>
  );
}

function Decision({ review, mayDecide }: { review: RiskReview; mayDecide: boolean }) {
  if (review.status === "OPEN") {
    return (
      <>
        <h2 className={styles.sectionTitle}>Your decision</h2>
        {mayDecide ? <DecideReview review={review} /> : <p className="text-sm">Your role can look at this but not decide it.</p>}
      </>
    );
  }
  return (
    <>
      <h2 className={styles.sectionTitle}>Decision</h2>
      <dl className={`${styles.dl} sm:grid-cols-[5rem_1fr]!`}>
        <dt>Answer</dt>
        <dd>{STATUSES[review.status]}</dd>
        <dt>By</dt>
        <dd>{review.decidedBy ?? "Nobody had to"}</dd>
        <dt>When</dt>
        <dd>{formatTime(review.decidedAt)}</dd>
        {review.note && (
          <>
            <dt>Note</dt>
            <dd>{review.note}</dd>
          </>
        )}
      </dl>
    </>
  );
}

function Facts({ review }: { review: RiskReview }) {
  const ids = [
    ["Customer", review.buyerId, review.buyerId && customerPath("buyer", review.buyerId)],
    ["Sent to", review.counterpartyId, review.counterpartyId && customerPath("buyer", review.counterpartyId)],
    ["Shop", review.merchantId, review.merchantId && customerPath("merchant", review.merchantId)],
    ["Order", review.orderId, null],
    ["In the ledger", review.referenceId, `/ledger?q=${review.referenceId}`],
  ] as const;
  return (
    <section className={styles.section}>
      <h2 className={styles.sectionTitle}>What we knew</h2>
      <dl className={styles.dl}>
        {Object.entries(SIGNALS)
          .filter(([name]) => name in review.signals)
          .map(([name, [label]]) => (
            <div key={name} className="contents">
              <dt>{label}</dt>
              <dd className="tabular">{showSignal(name, review.signals[name], review.currency)}</dd>
            </div>
          ))}
        {ids
          .filter(([, value]) => value)
          .map(([label, value, href]) => (
            <div key={label} className="contents">
              <dt>{label}</dt>
              <dd className={styles.mono}>{href ? <Link href={href}>{value}</Link> : value}</dd>
            </div>
          ))}
      </dl>
    </section>
  );
}

const OUTCOMES: Record<string, string> = { DECLINED: "The bank declined the card", DISPUTED: "Later said it was not theirs" };

// Nothing for what simply went through.
function whatHappened({ action, enforced, reasons }: RiskCheck): string | null {
  if (action === "ALLOW") return null;
  return `${enforced ? ACTIONS[action] : "Looked wrong, let through"}: ${reasons[0]?.text}`;
}

function Earlier({ checks }: { checks: RiskCheck[] }) {
  return (
    <ul className="divide-y text-sm">
      {checks.map((check) => (
        <li key={check.id} className="flex items-baseline justify-between gap-4 py-3">
          <span className="min-w-0">
            {OPERATIONS[check.operation]}
            <span className="text-muted-foreground mt-1 block text-xs text-pretty">
              {[formatTime(check.createdAt), whatHappened(check), check.outcome && OUTCOMES[check.outcome]].filter(Boolean).join(". ")}
            </span>
          </span>
          <span className="tabular shrink-0 font-medium">{formatMoney(check.amountMinor, check.currency)}</span>
        </li>
      ))}
    </ul>
  );
}
