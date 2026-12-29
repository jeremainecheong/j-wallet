import Link from "next/link";
import { AlertCircle } from "@/components/icons";
import type { Incident } from "@/lib/status";
import { readStatus } from "@/lib/statusServer";

// One line above the dashboard while something is wrong, so a shop does not
// look for the fault on its own side. Quiet when we cannot tell: the page
// below then shows its own errors.
export async function StatusNotice() {
  const incidents = ((await readStatus()).status?.open ?? []).filter((one) => one.kind === "INCIDENT");
  if (incidents.length === 0) return null;
  const worst: Incident = incidents.find((one) => one.level === "OUTAGE") ?? incidents[0];
  return (
    <p className="bg-warning/10 flex items-start gap-3 rounded-2xl px-4 py-3 text-sm">
      <AlertCircle className="mt-0.5 size-4 shrink-0" aria-hidden />
      <span>
        <span className="font-medium">{worst.title}.</span> It is on our side.{" "}
        <Link href={`/status#${worst.id}`} className="underline underline-offset-4">
          See what we know
        </Link>
      </span>
    </p>
  );
}
