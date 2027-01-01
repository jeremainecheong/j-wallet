import type { Metadata } from "next";
import { Suspense } from "react";
import { LookUpForm } from "@/components/ops/LookUpForm";
import { DataError, Figures, Loading, OpsHead } from "@/components/ops/parts";
import { ui as styles } from "@/components/ops/ui";
import { Time } from "@/components/Time";
import { opsRest } from "@/lib/ops/client";
import type { Cleanup } from "@/lib/ops/personalData";
import { cn } from "@/lib/utils";

export const metadata: Metadata = { title: "Personal data" };

export default function PersonalDataPage() {
  return (
    <>
      <OpsHead title="Personal data">Accounts people asked us to delete, and what is removed once it is too old. Both run by themselves every hour.</OpsHead>
      <Suspense fallback={<Loading />}>
        <Overview />
      </Suspense>
    </>
  );
}

async function Overview() {
  let cleanup: Cleanup;
  try {
    cleanup = await opsRest<Cleanup>("/ops/personal-data");
  } catch (error) {
    return <DataError error={error} />;
  }
  return (
    <>
      <Figures
        label="Accounts"
        rows={[
          ["To be deleted", cleanup.scheduled.toLocaleString("en-US")],
          ["Held up by open money", cleanup.held.toLocaleString("en-US")],
          ["Deleted so far", cleanup.deleted.toLocaleString("en-US")],
        ]}
      />
      <section className="space-y-4">
        <h2 className={styles.sectionTitle}>Old data</h2>
        <div className={styles.tableWrap} tabIndex={0} role="region" aria-label="Old data">
          <table className={styles.table}>
            <thead>
              <tr>
                <th>What</th>
                <th className={styles.wide}>Kept for</th>
                <th className={styles.wide}>Cleaned</th>
                <th className={cn("tabular", styles.wide)}>Removed then</th>
                <th className="tabular">
                  <span className={styles.wide}>In all</span>
                  <span className="md:hidden">Removed</span>
                </th>
              </tr>
            </thead>
            <tbody>
              {cleanup.rules.map((rule) => (
                <tr key={rule.key}>
                  <td className="whitespace-normal!">
                    {rule.what}
                    <span className="text-muted-foreground mt-1 block text-xs md:hidden">
                      Kept for {rule.keep}, {rule.ran_at ? <>cleaned <Time at={Date.parse(rule.ran_at) / 1000} /></> : "not cleaned yet"}
                    </span>
                  </td>
                  <td className={cn("whitespace-nowrap", styles.wide)}>{rule.keep}</td>
                  <td className={cn("whitespace-nowrap", styles.wide)}>{rule.ran_at ? <Time at={Date.parse(rule.ran_at) / 1000} /> : "Not yet"}</td>
                  <td className={cn(styles.num, styles.wide)}>{rule.removed.toLocaleString("en-US")}</td>
                  <td className={styles.num}>{rule.removed_total.toLocaleString("en-US")}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </section>
      {cleanup.may_look_up && (
        <section className={styles.section}>
          <h2 className={styles.sectionTitle}>Who a deleted account belonged to</h2>
          <p className="text-muted-foreground max-w-2xl text-sm text-pretty">
            We keep this for five years, for courts and authorities. Your name and your reason go to the audit log.
          </p>
          <LookUpForm />
        </section>
      )}
    </>
  );
}
