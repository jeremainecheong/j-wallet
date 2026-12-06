import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { OpsNav, OpsNavLinks } from "@/components/ops/OpsNav";
import styles from "./ops.module.css";

export const metadata: Metadata = {
  title: { template: "%s · J-Wallet ops", default: "J-Wallet ops" },
};

// Ops console shell. Every page under (ops) is read-only: actions belong to
// the service that owns the data (dispute workflow, recon, core).
export default function OpsLayout({ children }: { children: React.ReactNode }) {
  return (
    <div className={styles.shell}>
      <header className={styles.header}>
        <Link href="/" className={styles.brand}>
          J-Wallet ops
        </Link>
        <Suspense fallback={<OpsNavLinks pathname={null} />}>
          <OpsNav />
        </Suspense>
        <span className={styles.mode}>Read-only · Stripe sandbox</span>
      </header>
      <main className={styles.main}>{children}</main>
    </div>
  );
}
