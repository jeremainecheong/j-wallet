import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { ArtIcon } from "@/components/art-icons";
import { ArrowRight } from "@/components/icons";
import { Records } from "@/components/merchant/Records";
import { Time } from "@/components/Time";
import { WithMerchant } from "@/components/merchant/guard";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { StatusBadge } from "@/components/StatusBadge";
import { Skeleton } from "@/components/ui/skeleton";
import { merchantApi, type Dispute, type List } from "@/lib/merchant/api";
import { dueIn, respondable } from "@/lib/merchant/disputes";
import { restMoney } from "@/lib/merchant/format";
import { disputeReason, disputeStatus } from "@/lib/merchant/words";
import { cn } from "@/lib/utils";

export const metadata: Metadata = { title: "Disputes" };

export default function DisputesPage() {
  return (
    <>
      <PageHeader
        title="Disputes"
        description="When a buyer asks their bank for the money back. Answer with proof before the deadline, or accept it."
      />
      <Suspense fallback={<Skeleton className="h-72 rounded-[1.75rem]" />}>
        <WithMerchant>{() => Disputes()}</WithMerchant>
      </Suspense>
    </>
  );
}

async function Disputes() {
  const { data } = await merchantApi<List<Dispute>>("/v1/disputes?limit=100");
  if (data.length === 0) {
    return (
      <div className="rise-in flex flex-col items-center px-6 py-14 text-center">
        <ArtIcon name="shield" className="mb-5 size-40" />
        <h2 className="font-display text-[2.1rem] leading-[1.06]">No disputes</h2>
        <p className="text-muted-foreground mt-2 max-w-sm text-pretty">Long may it last. If a buyer ever asks their bank for the money back, you answer it here.</p>
      </div>
    );
  }
  // The soonest deadline first.
  const waiting = data.filter(respondable).sort((a, b) => (a.evidence_details.due_by ?? Infinity) - (b.evidence_details.due_by ?? Infinity));
  const answered = data.filter((dispute) => !respondable(dispute));
  return (
    <>
      {waiting.length > 0 && (
        <section aria-labelledby="waiting" className="rise-in">
          <h2 id="waiting" className="font-display mb-4 text-2xl">
            {waiting.length === 1 ? "One needs your answer" : `${waiting.length} need your answer`}
          </h2>
          <ul className="divide-y border-y">
            {waiting.map((dispute) => {
              const due = dueIn(dispute);
              return (
                <li key={dispute.id} className="group hover:bg-accent/40 relative grid items-center gap-x-10 gap-y-2 py-6 transition-colors sm:grid-cols-[minmax(0,1fr)_minmax(0,1.4fr)_auto]">
                  <p className={cn("font-display text-[2.1rem] leading-none", due?.urgent && "text-destructive")}>{due?.label ?? "Waiting"}</p>
                  <div className="min-w-0">
                    <Link
                      href={`/dashboard/disputes/${dispute.id}`}
                      className="focus-visible:after:ring-ring/60 text-[1.05rem] font-semibold tracking-tight outline-none after:absolute after:inset-0 focus-visible:after:rounded-lg focus-visible:after:ring-[3px] focus-visible:after:ring-inset"
                    >
                      {disputeReason(dispute.reason)}
                    </Link>
                    <p className="text-muted-foreground">
                      Answer by <Time at={dispute.evidence_details.due_by} />
                    </p>
                  </div>
                  <p className="tabular flex items-center gap-4 text-xl font-semibold tracking-tight">
                    {restMoney(dispute.amount, dispute.currency)}
                    <ArrowRight className="text-muted-foreground size-5 transition-transform group-hover:translate-x-0.5 motion-reduce:transition-none max-sm:hidden" aria-hidden />
                  </p>
                </li>
              );
            })}
          </ul>
        </section>
      )}
      {answered.length > 0 && (
        <section aria-labelledby="answered" className="rise-in" style={{ "--i": 1 } as React.CSSProperties}>
          <h2 id="answered" className="font-display mb-3 text-2xl">
            {waiting.length > 0 ? "The others" : "All disputes"}
          </h2>
          <Records
            what="Dispute"
            whenLabel="Opened"
            rows={answered.map((dispute) => ({
              id: dispute.id,
              href: `/dashboard/disputes/${dispute.id}`,
              name: disputeReason(dispute.reason),
              status: <StatusBadge status={dispute.disposition ?? dispute.status} label={disputeStatus(dispute.disposition ?? dispute.status)} />,
              when: <Time at={dispute.created} />,
              amount: restMoney(dispute.amount, dispute.currency),
            }))}
          />
        </section>
      )}
    </>
  );
}
