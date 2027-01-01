import { Tabs } from "@/components/shell/Tabs";

const TABS = {
  waiting: ["Waiting", "/risk"],
  settled: ["Settled", "/risk?view=settled"],
  patterns: ["Patterns", "/risk/patterns"],
  rules: ["Rules", "/risk/rules"],
} as const;

export function RiskTabs({ active }: { active: keyof typeof TABS }) {
  return <Tabs label="Fraud views" items={Object.entries(TABS).map(([key, [label, href]]) => ({ label, href, on: key === active }))} />;
}
