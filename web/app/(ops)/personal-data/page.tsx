import type { Metadata } from "next";
import { Suspense } from "react";
import { LookUpForm } from "@/components/ops/LookUpForm";
import { DataError, Loading } from "@/components/ops/parts";
import { ui as styles } from "@/components/ops/ui";
import { Time } from "@/components/Time";
import { opsRest } from "@/lib/ops/client";
import type { Cleanup } from "@/lib/ops/personalData";

export const metadata: Metadata = { title: "Personal data" };

export default function PersonalDataPage() {
  return (
    <>
      <h1 className={styles.pageTitle}>Personal data</h1>
      <p className={styles.lead}>
        Accounts people asked us to delete, and what is removed once it is too old. Both run by themselves every hour.
      </p>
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
      <div className={`${styles.tiles} lg:grid-cols-3!`}>
        <Tile label="To be deleted" value={cleanup.scheduled} />
        <Tile label="Held up by open money" value={cleanup.held} />
        <Tile label="Deleted so far" value={cleanup.deleted} />
      </div>
      <section className={styles.section}>
        <h2 className={styles.sectionTitle}>Old data</h2>
        <div className={styles.tableWrap} tabIndex={0} role="region" aria-label="Old data">
          <table className={styles.table}>
            <thead>
              <tr>
                <th>What</th>
                <th>Kept for</th>
                <th>Last clean-up</th>
                <th className="tabular">Removed then</th>
                <th className="tabular">In all</th>
              </tr>
            </thead>
            <tbody>
              {cleanup.rules.map((rule) => (
                <tr key={rule.key}>
                  <td className="whitespace-normal! max-md:min-w-56">{rule.what}</td>
                  <td className="whitespace-nowrap">{rule.keep}</td>
                  <td className="whitespace-nowrap">{rule.ran_at ? <Time at={Date.parse(rule.ran_at) / 1000} /> : "Not yet"}</td>
                  <td className={styles.num}>{rule.removed.toLocaleString("en-US")}</td>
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

function Tile({ label, value }: { label: string; value: number }) {
  return (
    <div className={styles.tile}>
      <div className={styles.tileLabel}>{label}</div>
      <div className={styles.tileValue}>{value.toLocaleString("en-US")}</div>
    </div>
  );
}
