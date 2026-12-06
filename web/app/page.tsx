import Link from "next/link";
import styles from "./home.module.css";

const routes = [
  { href: "/checkout/demo", label: "Buyer checkout", phase: "Phase 2" },
  { href: "/wallet", label: "Buyer wallet", phase: "Phase 2" },
  { href: "/dashboard", label: "Merchant dashboard", phase: "Phase 4" },
  { href: "/recon", label: "Ops: reconciliation", phase: "Phase 5" },
  { href: "/disputes", label: "Ops: disputes", phase: "Phase 5" },
  { href: "/ledger", label: "Ops: ledger lookup", phase: "Phase 5" },
];

export default function Home() {
  return (
    <main className={styles.main}>
      <h1 className={styles.title}>J-Wallet</h1>
      <p className={styles.lead}>Marketplace payments and wallet. Stripe sandbox only; no real money moves.</p>
      <ul className={styles.list}>
        {routes.map((r) => (
          <li key={r.href}>
            <Link href={r.href}>{r.label}</Link>
            <span className={styles.phase}>{r.phase}</span>
          </li>
        ))}
      </ul>
    </main>
  );
}
