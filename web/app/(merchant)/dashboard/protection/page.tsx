import type { Metadata } from "next";
import { Suspense } from "react";
import { WithMerchant } from "@/components/merchant/guard";
import { Records } from "@/components/merchant/Records";
import { ProtectionForm } from "@/components/protection/ProtectionForm";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { StatusBadge } from "@/components/StatusBadge";
import { Time } from "@/components/Time";
import { Skeleton } from "@/components/ui/skeleton";
import { restMoney } from "@/lib/merchant/format";
import { LEVELS, PAYMENT_STATUS, protectionLine, type Protection } from "@/lib/merchant/protection";
import { currentTeam, teamApi } from "@/lib/team/api";
import { can } from "@/lib/team/team";

export const metadata: Metadata = { title: "Protection" };

export default function ProtectionPage() {
  return (
    <>
      <PageHeader title="Protection" description="We check every payment to you for stolen cards and taken-over accounts before it goes through." />
      <Suspense fallback={<Skeleton className="h-96 rounded-[2rem]" />}>
        <WithMerchant>{() => Content()}</WithMerchant>
      </Suspense>
    </>
  );
}

async function Content() {
  const team = await currentTeam();
  const seen = await teamApi<Protection>(`/app/organisations/${team.organisation.id}/protection?merchant_id=${team.merchantId}`);
  return (
    <>
      <Results seen={seen} />
      <Settings seen={seen} manage={can(team, "account.manage")} />
      <Payments seen={seen} />
    </>
  );
}

function Results({ seen }: { seen: Protection }) {
  return (
    <section aria-label="Stopped for you" className="bg-vault ring-foil rise-in relative isolate overflow-hidden rounded-[2rem] p-6 md:p-8">
      <h2 className="text-vault-muted text-sm">Stopped for you in 30 days</h2>
      <p className="tabular mt-2 text-[2.6rem] big-text:text-[12vw] leading-none font-semibold tracking-tight md:text-[3.4rem]">
        {seen.stopped.toLocaleString("en-US")} {seen.stopped === 1 ? "payment" : "payments"}
      </p>
      <p className="text-vault-muted mt-3 text-sm">{protectionLine(seen, restMoney(seen.stopped_amount, seen.currency))}</p>
      {seen.checking > 0 && (
        <p className="mt-5 border-t border-white/10 pt-5 text-sm text-pretty">
          <strong className="font-semibold">{restMoney(seen.checking_amount, seen.currency)} is being checked.</strong>{" "}
          <span className="text-vault-muted">
            {seen.checking === 1 ? "The payment went" : `These ${seen.checking} payments went`} through, and the money is kept back until one of our people
            has looked. You need to do nothing, but wait with sending anything expensive.
          </span>
        </p>
      )}
    </section>
  );
}

function Settings({ seen, manage }: { seen: Protection; manage: boolean }) {
  const level = LEVELS.find(({ value }) => value === seen.strictness) ?? LEVELS[1];
  return (
    <section className="surface rise-in p-6 md:p-8" style={{ "--i": 1 } as React.CSSProperties}>
      <h2 className="text-lg font-semibold tracking-tight">How careful should we be?</h2>
      {manage ? (
        <ProtectionForm strictness={seen.strictness} guestLimit={seen.guest_limit} currency={seen.currency} />
      ) : (
        <p className="text-muted-foreground mt-2 text-sm text-pretty">
          {level.label}. {seen.guest_limit ? `Above ${restMoney(seen.guest_limit, seen.currency)}, customers sign in to pay by card. ` : ""}Owners and admins can
          change this.
        </p>
      )}
    </section>
  );
}

function Payments({ seen }: { seen: Protection }) {
  if (seen.payments.length === 0) return null;
  return (
    <section className="rise-in" style={{ "--i": 2 } as React.CSSProperties}>
      <h2 className="mb-3 text-lg font-semibold tracking-tight">Stopped or looked at</h2>
      <div className="surface overflow-hidden">
        <Records
          what="Why"
          whenLabel="When"
          rows={seen.payments.map((payment, index) => {
            const { label, tone } = PAYMENT_STATUS[payment.status];
            return {
              id: `${payment.order_id}-${index}`,
              href: `/dashboard/orders/${payment.order_id}`,
              name: payment.reasons[0] ?? "It did not look right to us",
              note: payment.reasons.slice(1).join(". "),
              status: <StatusBadge status={tone} label={label} />,
              when: <Time at={payment.created_at} />,
              amount: restMoney(payment.amount, payment.currency),
            };
          })}
        />
      </div>
    </section>
  );
}
