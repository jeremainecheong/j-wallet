import { redirect } from "next/navigation";
import { AlertCircle } from "@/components/icons";
import { StatusBadge } from "@/components/StatusBadge";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Badge } from "@/components/ui/badge";
import { Skeleton } from "@/components/ui/skeleton";
import { OpsApiError, OpsSignInRequired } from "@/lib/ops/client";
import { humanize } from "@/lib/ops/format";

export function DataError({ error }: { error: unknown }) {
  if (error instanceof OpsSignInRequired) redirect("/ops/sign-in");
  const message = error instanceof OpsApiError ? error.message : "Unexpected error while loading ops data.";
  if (!(error instanceof OpsApiError)) console.error(error);
  return (
    <Alert variant="destructive">
      <AlertCircle />
      <AlertTitle>Could not load this view.</AlertTitle>
      <AlertDescription>{message}</AlertDescription>
    </Alert>
  );
}

export function Loading() {
  return (
    <div className="space-y-4" aria-busy="true" aria-label="Loading">
      <Skeleton className="h-28 rounded-3xl" />
      <Skeleton className="h-72 rounded-3xl" />
    </div>
  );
}

type Tone = "ok" | "warn" | "bad" | "neutral";
const toneVariant = { ok: "success", warn: "warning", bad: "destructive", neutral: "secondary" } as const;

export function Pill({ tone = "neutral", children }: { tone?: Tone; children: React.ReactNode }) {
  return <Badge variant={toneVariant[tone]}>{children}</Badge>;
}

export function StatusPill({ status }: { status: string }) {
  return <StatusBadge status={status} label={humanize(status)} />;
}

export function JsonDetails({ value, label = "Details" }: { value: unknown; label?: string }) {
  if (value === null || value === undefined) return <span className="text-muted-foreground">—</span>;
  return (
    <details className="group text-sm">
      <summary className="text-primary cursor-pointer select-none hover:underline">{label}</summary>
      <pre className="bg-muted mt-2 max-h-80 overflow-auto rounded-md border p-3 font-mono text-xs">{JSON.stringify(value, null, 2)}</pre>
    </details>
  );
}

export function Empty({ children }: { children: React.ReactNode }) {
  return <div className="text-muted-foreground py-10 text-center text-sm">{children}</div>;
}
