import styles from "@/app/(ops)/ops.module.css";
import { OpsApiError } from "@/lib/ops/client";
import { humanize } from "@/lib/ops/format";

export function DataError({ error }: { error: unknown }) {
  const message = error instanceof OpsApiError ? error.message : "Unexpected error while loading ops data.";
  if (!(error instanceof OpsApiError)) console.error(error);
  return (
    <div className={styles.error} role="alert">
      <strong>Could not load this view.</strong> {message}
    </div>
  );
}

export function Loading() {
  return <div className={styles.skeleton} aria-busy="true" aria-label="Loading" />;
}

type Tone = "ok" | "warn" | "bad" | "neutral";

const toneClass: Record<Tone, string> = {
  ok: styles.pillOk,
  warn: styles.pillWarn,
  bad: styles.pillBad,
  neutral: styles.pill,
};

export function Pill({ tone = "neutral", children }: { tone?: Tone; children: React.ReactNode }) {
  return <span className={toneClass[tone]}>{children}</span>;
}

const statusTones: Record<string, Tone> = {
  DONE: "ok",
  WON: "ok",
  WARNING_CLOSED: "ok",
  CLAIMED: "warn",
  QUEUED: "neutral",
  UNDER_REVIEW: "warn",
  WARNING_UNDER_REVIEW: "warn",
  NEEDS_RESPONSE: "bad",
  WARNING_NEEDS_RESPONSE: "bad",
  FAILED: "bad",
  LOST: "bad",
  ACCEPTED: "neutral",
};

export function StatusPill({ status }: { status: string }) {
  return <Pill tone={statusTones[status] ?? "neutral"}>{humanize(status)}</Pill>;
}

export function JsonDetails({ value, label = "Details" }: { value: unknown; label?: string }) {
  if (value === null || value === undefined) return <span className={styles.muted}>—</span>;
  return (
    <details className={styles.details}>
      <summary>{label}</summary>
      <pre className={styles.pre}>{JSON.stringify(value, null, 2)}</pre>
    </details>
  );
}

export function Empty({ children }: { children: React.ReactNode }) {
  return <div className={styles.empty}>{children}</div>;
}
