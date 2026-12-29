import type { Metadata } from "next";
import { Suspense } from "react";
import { DataError, Empty, Loading } from "@/components/ops/parts";
import { AddEntryDialog, NewRuleDialog, RemoveButton } from "@/components/ops/RiskForms";
import { RiskTabs } from "@/components/ops/RiskTabs";
import { ui as styles } from "@/components/ops/ui";
import { StatusBadge } from "@/components/StatusBadge";
import { opsQuery } from "@/lib/ops/client";
import { formatTime } from "@/lib/ops/format";
import type { Operator } from "@/lib/ops/queries";
import { describeRule, KINDS, RISK_RULES, type RiskEntry, type RiskRule } from "@/lib/ops/risk";

export const metadata: Metadata = { title: "Fraud rules and lists" };

export default function RiskRulesPage() {
  return (
    <>
      <h1 className={styles.pageTitle}>Fraud</h1>
      <p className={styles.lead}>
        The lists come first, then your own rules, then the score. A rule is tried on the last 30 days before it is switched on, so you see how
        many honest customers it would have stopped.
      </p>
      <RiskTabs active="rules" />
      <Suspense fallback={<Loading />}>
        <RulesContent />
      </Suspense>
    </>
  );
}

async function RulesContent() {
  let data: { operator: Pick<Operator, "role">; riskRules: RiskRule[]; riskEntries: RiskEntry[] };
  try {
    data = await opsQuery(RISK_RULES);
  } catch (error) {
    return <DataError error={error} />;
  }
  const { role } = data.operator;
  return (
    <>
      <Rules rules={data.riskRules} mayChange={role === "ADMIN"} />
      <Entries entries={data.riskEntries} mayChange={role !== "VIEWER"} />
    </>
  );
}

function Head({ title, children }: { title: string; children?: React.ReactNode }) {
  return (
    <div className="flex flex-wrap items-center justify-between gap-3">
      <h2 className={styles.sectionTitle}>{title}</h2>
      {children}
    </div>
  );
}

function Rules({ rules, mayChange }: { rules: RiskRule[]; mayChange: boolean }) {
  return (
    <section className={styles.section}>
      <Head title="Your own rules">{mayChange ? <NewRuleDialog /> : <span className={styles.muted}>Only administrators change rules</span>}</Head>
      {rules.length === 0 ? (
        <Empty>No rules of your own. The built-in score decides.</Empty>
      ) : (
        <ul className="divide-y text-sm">
          {rules.map((rule) => (
            <li key={rule.id} className="flex flex-wrap items-center justify-between gap-x-4 gap-y-3 py-4">
              <div className="min-w-0 flex-1 basis-64">
                <p className="text-base font-medium">{rule.name}</p>
                <p className="mt-1 text-pretty">{describeRule(rule)}</p>
                <p className={`${styles.muted} mt-1`}>
                  {rule.createdBy}, {formatTime(rule.createdAt)}
                </p>
              </div>
              {mayChange && <RemoveButton id={rule.id} what="rule" name={rule.name} />}
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}

function Entries({ entries, mayChange }: { entries: RiskEntry[]; mayChange: boolean }) {
  return (
    <section className={styles.section}>
      <Head title="Always stopped, always trusted">{mayChange && <AddEntryDialog />}</Head>
      {entries.length === 0 ? (
        <Empty>Nobody is on a list.</Empty>
      ) : (
        <ul className="divide-y text-sm">
          {entries.map((entry) => (
            <li key={entry.id} className="flex flex-wrap items-center justify-between gap-x-4 gap-y-3 py-4">
              <div className="min-w-0 flex-1 basis-64">
                <p className="flex flex-wrap items-center gap-2">
                  <StatusBadge
                    status={entry.treatment === "TRUST" ? "approved" : "declined"}
                    label={entry.treatment === "TRUST" ? "Trusted" : "Stopped"}
                  />
                  {KINDS[entry.kind]}
                  <span className={`${styles.mono} min-w-0 break-all`}>{entry.value}</span>
                </p>
                <p className={`${styles.muted} mt-1`}>
                  {entry.note && `${entry.note.replace(/[.]$/, "")}. `}
                  {entry.createdBy}, {formatTime(entry.createdAt)}
                </p>
              </div>
              {mayChange && <RemoveButton id={entry.id} what="entry" name={`${KINDS[entry.kind]} ${entry.value}`} />}
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}
