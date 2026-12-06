import Link from "next/link";
import styles from "@/app/home.module.css";

export function Placeholder({ title, phase, children }: { title: string; phase: string; children?: React.ReactNode }) {
  return (
    <main className={styles.main}>
      <h1 className={styles.title}>{title}</h1>
      <p className={styles.lead}>Arrives in {phase}.</p>
      {children}
      <Link href="/">Back</Link>
    </main>
  );
}
