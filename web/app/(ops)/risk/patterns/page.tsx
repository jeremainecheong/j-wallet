import type { Metadata } from "next";
import { Suspense } from "react";
import { Records } from "@/components/merchant/Records";
import { DataError, Empty, Loading } from "@/components/ops/parts";
import { RiskTabs } from "@/components/ops/RiskTabs";
import { ui as styles } from "@/components/ops/ui";
import { StatusBadge } from "@/components/StatusBadge";
import { Card } from "@/components/ui/card";
import { opsQuery } from "@/lib/ops/client";
import { customerPath } from "@/lib/ops/customers";
import { formatMoney, formatTime } from "@/lib/ops/format";
import { describeFinding, RISK_FINDINGS, type RiskFinding } from "@/lib/ops/risk";

export const metadata: Metadata = { title: "Fraud patterns" };

export default function RiskPatternsPage() {
  return (
    <>
      <h1 className={styles.pageTitle}>Fraud</h1>
      <p className={styles.lead}>
        What shows only when many payments are seen together, each of them harmless by itself. While a pattern is being watched, new payments
        and transfers that belong to it wait for a person or are stopped.
      </p>
      <RiskTabs active="patterns" />
      <Suspense fallback={<Loading />}>
        <Patterns />
      </Suspense>
    </>
  );
}

async function Patterns() {
  let findings: RiskFinding[];
  try {
    findings = (await opsQuery<{ riskFindings: RiskFinding[] }>(RISK_FINDINGS)).riskFindings;
  } catch (error) {
    return <DataError error={error} />;
  }
  if (findings.length === 0) return <Empty>No patterns in the last day.</Empty>;
  const now = new Date();
  return (
    <Card className="py-0">
      <Records
        what="What was seen"
        whenLabel="Last seen"
        rows={findings.map((finding) => {
          const { name, note } = describeFinding(finding);
          const customer = finding.buyerId && `Customer ${finding.buyerId.slice(0, 8)}`;
          const watched = new Date(finding.expiresAt) > now;
          return {
            id: finding.id,
            href: finding.buyerId ? customerPath("buyer", finding.buyerId) : undefined,
            name,
            note: [customer, note].filter(Boolean).join(": "),
            phoneNote: customer ?? note,
            status: <StatusBadge status={watched ? "pending" : "ended"} label={watched ? "Being watched" : "Over"} />,
            when: formatTime(finding.seenAt),
            amount: formatMoney(finding.evidence.amount, finding.evidence.currency),
          };
        })}
      />
    </Card>
  );
}
