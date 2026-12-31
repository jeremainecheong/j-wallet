import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { ArtIcon } from "@/components/art-icons";
import { ArrowRight } from "@/components/icons";
import { WithMerchant } from "@/components/merchant/guard";
import { SwitchedOff } from "@/components/merchant/SwitchedOff";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { StatusBadge } from "@/components/StatusBadge";
import { NewPlanDialog } from "@/components/subscriptions/forms";
import { Subscribers } from "@/components/subscriptions/Subscribers";
import { SubscriptionResults } from "@/components/subscriptions/SubscriptionResults";
import { Can } from "@/components/team/Can";
import { Skeleton } from "@/components/ui/skeleton";
import { merchantApi, type List } from "@/lib/merchant/api";
import { countsText, headCount, PLAN_STATE, termsText, type Plan, type Results, type Subscriber } from "@/lib/merchant/subscriptions";
import { currentTeam, teamApi } from "@/lib/team/api";

export const metadata: Metadata = { title: "Subscriptions" };

export default function SubscriptionsPage() {
  return (
    <>
      <PageHeader
        title="Subscriptions"
        description="A pass, a box, a membership. People join once, and the money comes in by itself."
        actions={
          <Can permission="payments.manage">
            <NewPlanDialog />
          </Can>
        }
      />
      <SwitchedOff feature="subscriptions" />
      <Suspense
        fallback={
          <div className="space-y-8" aria-busy="true" aria-label="Loading subscriptions">
            <Skeleton className="h-96 rounded-[2rem]" />
            <Skeleton className="h-60 rounded-3xl" />
          </div>
        }
      >
        <WithMerchant>{() => Content()}</WithMerchant>
      </Suspense>
    </>
  );
}

const RECENT = 10;

async function Content() {
  const team = await currentTeam();
  const [results, plans, overdue, latest] = await Promise.all([
    teamApi<Results>(`/app/organisations/${team.organisation.id}/subscriptions?merchant_id=${team.merchantId}`),
    merchantApi<List<Plan>>("/v1/subscription_plans?limit=100"),
    merchantApi<List<Subscriber>>("/v1/subscriptions?status=past_due&limit=20"),
    merchantApi<List<Subscriber>>(`/v1/subscriptions?limit=${RECENT}`),
  ]);
  if (plans.data.length === 0) {
    return (
      <div className="surface rise-in flex flex-col items-center px-6 py-14 text-center">
        <ArtIcon name="coin" className="mb-4 size-32" />
        <h2 className="font-display text-2xl">Money that comes back every month</h2>
        <p className="text-muted-foreground mt-2 max-w-sm text-pretty">
          Name a plan, set a price and how often it is paid, and put its code on the counter. We take the payments, try again when one fails, and write the emails.
        </p>
      </div>
    );
  }
  const standing = [...plans.data].sort((a, b) => Number(a.status === "ended") - Number(b.status === "ended"));
  return (
    <>
      <SubscriptionResults results={results} />
      {overdue.data.length > 0 && (
        <Part title="Payments that did not go through" note="Nothing to do: we tell the customer and try again. A word from you helps, too.">
          <Subscribers subscribers={overdue.data} plan />
        </Part>
      )}
      <Part title="Plans">
        <Plans plans={standing} />
      </Part>
      {latest.data.length > 0 && (
        <Part title="Newest members" note={latest.has_more ? "Open a plan to see everyone on it." : undefined}>
          <Subscribers subscribers={latest.data} plan />
        </Part>
      )}
    </>
  );
}

function Part({ title, note, children }: { title: string; note?: string; children: React.ReactNode }) {
  return (
    <section aria-label={title} className="rise-in space-y-3" style={{ "--i": 1 } as React.CSSProperties}>
      <div>
        <h2 className="font-display text-xl">{title}</h2>
        {note && <p className="text-muted-foreground mt-0.5 text-sm">{note}</p>}
      </div>
      {children}
    </section>
  );
}

function Plans({ plans }: { plans: Plan[] }) {
  return (
    <ul className="surface divide-y overflow-hidden">
      {plans.map((plan) => {
        const { status, label } = PLAN_STATE[plan.status];
        return (
          <li key={plan.id} className="group hover:bg-muted/40 relative flex items-center gap-4 px-5 py-4 md:px-6">
            <div className="min-w-0 flex-1">
              <Link
                href={`/dashboard/subscriptions/plans/${plan.id}`}
                className="focus-visible:after:ring-ring/60 font-medium break-words outline-none after:absolute after:inset-0 focus-visible:after:rounded-lg focus-visible:after:ring-[3px] focus-visible:after:ring-inset"
              >
                {plan.name}
              </Link>
              <p className="text-muted-foreground text-sm">
                {termsText(plan)}
                <span className="max-sm:hidden"> · {countsText(plan.subscribers)}</span>
              </p>
            </div>
            {plan.status !== "active" && <StatusBadge status={status} label={label} />}
            <p className="text-right">
              <span className="tabular block text-xl font-semibold">{headCount(plan.subscribers)}</span>
              <span className="text-muted-foreground text-xs">{headCount(plan.subscribers) === 1 ? "member" : "members"}</span>
            </p>
            <ArrowRight className="text-muted-foreground size-4 transition-transform group-hover:translate-x-0.5 motion-reduce:transition-none max-md:hidden" aria-hidden />
          </li>
        );
      })}
    </ul>
  );
}
