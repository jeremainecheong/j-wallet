import type { Metadata } from "next";
import { CustomerSearch } from "@/components/ops/CustomerSearch";
import { ui as styles } from "@/components/ops/ui";

export const metadata: Metadata = { title: "Customers" };

export default function CustomersPage() {
  return (
    <>
      <h1 className={styles.pageTitle}>Customers</h1>
      <p className={styles.lead}>Find a buyer or a shop from whatever they told you, and see everything that happened to them.</p>
      <CustomerSearch />
    </>
  );
}
