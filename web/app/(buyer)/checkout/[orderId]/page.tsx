import { Suspense } from "react";
import type { Metadata } from "next";
import { Checkout } from "./Checkout";
import styles from "./checkout.module.css";

export const metadata: Metadata = { title: "Checkout · J-Wallet" };

async function CheckoutForOrder({ params }: { params: Promise<{ orderId: string }> }) {
  const { orderId } = await params;
  return <Checkout orderId={orderId} />;
}

export default function CheckoutPage({ params }: { params: Promise<{ orderId: string }> }) {
  return (
    <main className={styles.main}>
      <header className={styles.brand}>
        <span className={styles.logo}>J-Wallet</span>
        <span className={styles.sandbox}>Sandbox · no real money</span>
      </header>
      <Suspense fallback={<p className={styles.muted}>Loading order…</p>}>
        <CheckoutForOrder params={params} />
      </Suspense>
    </main>
  );
}
