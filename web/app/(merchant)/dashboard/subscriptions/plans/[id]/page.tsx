import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { ChevronLeft } from "@/components/icons";
import { ShareLink } from "@/components/links/ShareLink";
import { WithMerchant } from "@/components/merchant/guard";
import { StatusBadge } from "@/components/StatusBadge";
import { EditPlanDialog, EndPlanDialog, SwitchPlanButton } from "@/components/subscriptions/forms";
import { Subscribers } from "@/components/subscriptions/Subscribers";
import { Can } from "@/components/team/Can";
import { Button } from "@/components/ui/button";
import { Card, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Skeleton } from "@/components/ui/skeleton";
import { MerchantApiError, merchantApi, type List } from "@/lib/merchant/api";
import { countsText, headCount, people, PLAN_STATE, planIncludes, termsText, type Plan, type Subscriber } from "@/lib/merchant/subscriptions";
import { siteOrigin } from "@/lib/origin";
import { freeDays } from "@/lib/subscriptions";

export const metadata: Metadata = { title: "Subscription plan" };

type Search = Promise<{ after?: string; left?: string }>;
type Params = Promise<{ id: string }>;

export default function PlanPage({ params, searchParams }: { params: Params; searchParams: Search }) {
  return (
    <>
      <Button asChild variant="ghost" size="sm" className="-ml-2 w-fit">
        <Link href="/dashboard/subscriptions">
          <ChevronLeft /> Subscriptions
        </Link>
      </Button>
      <Suspense fallback={<Skeleton className="h-[36rem] rounded-[2rem]" />}>
        <WithMerchant>{() => PlanDetail({ params, searchParams })}</WithMerchant>
      </Suspense>
    </>
  );
}

async function PlanDetail({ params, searchParams }: { params: Params; searchParams: Search }) {
  const { id } = await params;
  const { after, left } = await searchParams;
  const list = new URLSearchParams({ plan: id, limit: "50", ...(left ? { status: "canceled" } : {}), ...(after ? { starting_after: after } : {}) });
  let plan: Plan;
  let subscribers: List<Subscriber>;
  try {
    [plan, subscribers] = await Promise.all([
      merchantApi<Plan>(`/v1/subscription_plans/${encodeURIComponent(id)}`),
      merchantApi<List<Subscriber>>(`/v1/subscriptions?${list}`),
    ]);
  } catch (error) {
    if (!(error instanceof MerchantApiError && error.status === 404)) throw error;
    return (
      <Card>
        <CardHeader>
          <CardTitle>Plan not found</CardTitle>
          <CardDescription>It may belong to another business.</CardDescription>
        </CardHeader>
      </Card>
    );
  }
  const { status, label } = PLAN_STATE[plan.status];
  const here = `/dashboard/subscriptions/plans/${plan.id}`;
  const last = subscribers.data.at(-1);
  return (
    <>
      <div className="flex flex-wrap items-end justify-between gap-4">
        <div className="min-w-0 space-y-2">
          <h1 className="font-display text-3xl leading-[1.1] break-words md:text-[2.25rem]">{plan.name}</h1>
          <p className="text-muted-foreground flex flex-wrap items-center gap-x-3 gap-y-1 text-[0.95rem]">
            <span className="text-foreground font-medium">{termsText(plan)}</span>
            {plan.includes && <span className="text-foreground font-medium">{planIncludes(plan)}</span>}
            {plan.trial_days > 0 && <span>First {freeDays(plan.trial_days)}</span>}
            <StatusBadge status={status} label={label} />
            {plan.status === "active" && !plan.switchable && <span>Joined by link only</span>}
          </p>
          {plan.description && <p className="text-muted-foreground max-w-2xl text-[0.95rem] text-pretty">{plan.description}</p>}
        </div>
        {plan.status !== "ended" && (
          <Can permission="payments.manage">
            <div className="flex flex-wrap items-center gap-2">
              <EditPlanDialog plan={plan} />
              <SwitchPlanButton plan={plan} />
              <EndPlanDialog plan={plan} />
            </div>
          </Can>
        )}
      </div>
      <div className="grid items-start gap-6 lg:grid-cols-[minmax(0,1fr)_21rem]">
        <div className="min-w-0 space-y-6 max-lg:order-2">
          <section aria-label="Members" className="bg-vault ring-foil rise-in relative isolate overflow-hidden rounded-[2rem] p-6 md:p-8">
            <h2 className="text-vault-muted text-sm">Members now</h2>
            <p className="tabular mt-2 text-[2.6rem] leading-none font-semibold tracking-tight md:text-[3.4rem]">{people(headCount(plan.subscribers))}</p>
            <p className="text-vault-muted mt-3 text-sm">{countsText(plan.subscribers)}.</p>
          </section>
          <nav aria-label="Show" className="flex gap-2">
            {[
              { href: here, text: "Everyone", on: !left },
              { href: `${here}?left=1`, text: "Left", on: Boolean(left) },
            ].map(({ href, text, on }) => (
              <Button key={text} asChild size="sm" variant={on ? "default" : "secondary"}>
                <Link href={href} aria-current={on ? "page" : undefined} scroll={false}>
                  {text}
                </Link>
              </Button>
            ))}
          </nav>
          {subscribers.data.length > 0 ? (
            <Subscribers subscribers={subscribers.data} />
          ) : (
            <div className="surface px-6 py-12 text-center">
              <p className="font-medium">{left ? "Nobody has left" : "Nobody has joined yet"}</p>
              <p className="text-muted-foreground mt-1 text-sm">{left ? "May it stay that way." : "Put the code where people wait, like next to the till."}</p>
            </div>
          )}
          {(subscribers.has_more || after) && (
            <div className="flex gap-2">
              {after && (
                <Button asChild variant="outline">
                  <Link href={left ? `${here}?left=1` : here}>Back to the newest</Link>
                </Button>
              )}
              {subscribers.has_more && last && (
                <Button asChild variant="outline">
                  <Link href={`${here}?${new URLSearchParams({ ...(left ? { left: "1" } : {}), after: last.id })}`}>Show older</Link>
                </Button>
              )}
            </div>
          )}
        </div>
        {plan.status === "active" && (
          <section aria-label="Share" className="surface p-6">
            <ShareLink url={`${await siteOrigin()}${new URL(plan.url).pathname}`} title={plan.name} />
          </section>
        )}
      </div>
    </>
  );
}
