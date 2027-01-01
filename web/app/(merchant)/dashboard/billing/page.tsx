import type { Metadata } from "next";
import { Suspense } from "react";
import { Invoices } from "@/components/billing/Invoices";
import { Limits } from "@/components/billing/Limits";
import { PlanHero } from "@/components/billing/PlanHero";
import { PlanPicker } from "@/components/billing/PlanPicker";
import { PortalButton } from "@/components/billing/PortalButton";
import { ReturnFromCheckout } from "@/components/billing/ReturnFromCheckout";
import { UsageCard } from "@/components/billing/UsageCard";
import { ShieldAlert } from "@/components/icons";
import { WithMerchant } from "@/components/merchant/guard";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Skeleton } from "@/components/ui/skeleton";
import { day, money, salesStep, stepFor, usageByDay } from "@/lib/billing/plans";
import type { Billing, Invoice } from "@/lib/billing/types";
import type { List } from "@/lib/merchant/api";
import { currentTeam, teamApi } from "@/lib/team/api";
import { can } from "@/lib/team/team";

export const metadata: Metadata = { title: "Billing" };

// Before a shop has sales of its own, a typical card payment.
const TYPICAL_PAYMENT = 4_000;

export default function BillingPage({ searchParams }: { searchParams: Promise<{ checkout?: string }> }) {
  return (
    <>
      <PageHeader title="Billing" description="Your plan, what you have used of it, and what it costs." />
      <Suspense fallback={null}>
        <Returned searchParams={searchParams} />
      </Suspense>
      <Suspense fallback={<BillingSkeleton />}>
        <WithMerchant>{() => Content()}</WithMerchant>
      </Suspense>
    </>
  );
}

async function Returned({ searchParams }: { searchParams: Promise<{ checkout?: string }> }) {
  return (await searchParams).checkout === "success" ? <ReturnFromCheckout /> : null;
}

async function Content() {
  const team = await currentTeam();
  const path = `/app/organisations/${team.organisation.id}/billing`;
  const [billing, invoices] = await Promise.all([
    teamApi<Billing>(`${path}?merchant_id=${team.merchantId}`),
    teamApi<List<Invoice>>(`${path}/invoices`),
  ]);
  const { usage, plan } = billing;
  const canManage = can(team, "billing.manage");
  return (
    <>
      {billing.status === "past_due" && <PastDue billing={billing} invoices={invoices.data} canManage={canManage} />}
      <PlanHero billing={billing} canManage={canManage} />
      <div className="grid gap-x-14 gap-y-10 lg:grid-cols-[1.6fr_1fr]">
        <UsageCard usage={usage} days={usageByDay(usage, new Date())} overagePrice={money(plan.overage_price)} />
        <Limits limits={billing.limits} />
      </div>
      <div className="border-t pt-10">
        <PlanPicker
          plans={billing.plans}
          billing={{
            plan,
            pending_plan: billing.pending_plan,
            status: billing.status,
            current_period_end: billing.current_period_end,
          }}
          canManage={canManage}
          startAt={usage.payments > 0 ? salesStep(monthOf(usage)) : stepFor(plan, billing.plans, TYPICAL_PAYMENT)}
          averagePayment={usage.payments > 0 ? Math.max(100, Math.round(usage.volume.amount_minor / usage.payments)) : TYPICAL_PAYMENT}
        />
      </div>
      <Invoices invoices={invoices.data} />
    </>
  );
}

// This period's sales carried on at the same pace for a whole month.
function monthOf({ from, volume }: Billing["usage"]): number {
  const days = Math.max(1, (Date.now() - Date.parse(from)) / 86_400_000);
  return (volume.amount_minor / Math.min(30, days)) * 30;
}

function PastDue({ billing, invoices, canManage }: { billing: Billing; invoices: Invoice[]; canManage: boolean }) {
  const next = invoices.find((invoice) => invoice.status === "open")?.next_attempt_at;
  return (
    <Alert variant="warning">
      <ShieldAlert />
      <AlertTitle>Your card was not accepted</AlertTitle>
      <AlertDescription className="gap-3">
        <span>
          Change your card to stay on {billing.plan.name}.{next ? ` We try again ${day(next)}.` : ""} You can keep taking payments.
        </span>
        {canManage ? <PortalButton label="Change card" variant="outline" /> : <span>An owner or admin can do this.</span>}
      </AlertDescription>
    </Alert>
  );
}

function BillingSkeleton() {
  return (
    <>
      <Skeleton className="h-72 rounded-[1.75rem]" />
      <div className="grid gap-x-14 gap-y-10 lg:grid-cols-[1.6fr_1fr]">
        <Skeleton className="h-96 rounded-[1.25rem]" />
        <Skeleton className="h-96 rounded-[1.25rem]" />
      </div>
    </>
  );
}
