import Link from "next/link";
import { ui as styles } from "./ui";

const TABS = {
  waiting: ["Waiting", "/risk"],
  settled: ["Settled", "/risk?view=settled"],
  patterns: ["Patterns", "/risk/patterns"],
  rules: ["Rules", "/risk/rules"],
} as const;

export function RiskTabs({ active }: { active: keyof typeof TABS }) {
  return (
    <nav className={styles.tabs} aria-label="Fraud views">
      {Object.entries(TABS).map(([key, [label, href]]) => (
        <Link key={key} href={href} className={key === active ? styles.tabActive : styles.tab} aria-current={key === active ? "page" : undefined}>
          {label}
        </Link>
      ))}
    </nav>
  );
}
