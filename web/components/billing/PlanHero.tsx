import { PortalButton } from "@/components/billing/PortalButton";
import { day, rateText, shortMoney } from "@/lib/billing/plans";
import type { Billing } from "@/lib/billing/types";

const brand = (name: string) => ({ amex: "American Express", visa: "Visa" })[name] ?? name.charAt(0).toUpperCase() + name.slice(1);

// The plan in force, struck like the balance card.
export function PlanHero({ billing, canManage }: { billing: Billing; canManage: boolean }) {
  const { plan, rates, card, pending_plan: next } = billing;
  const currency = plan.price.currency;
  const free = billing.status === "free";
  const late = billing.status === "past_due";
  return (
    <section
      aria-labelledby="billing-plan"
      className="bg-brand ring-foil sheen relative isolate overflow-clip rounded-3xl p-6 text-white md:p-8"
      data-testid="billing-plan-card"
      data-plan={plan.id}
    >
      <div className="grid gap-8 lg:grid-cols-[1fr_auto] lg:items-end">
        <div>
          <p className="text-white/70 text-xs font-medium tracking-[0.14em] uppercase">Your plan</p>
          <h2 id="billing-plan" className="font-display mt-2 text-5xl big-text:text-[14vw] leading-[1.1] md:text-6xl">
            {plan.name}
          </h2>
          <p className="mt-4 text-lg">
            <span className="tabular font-semibold">{shortMoney(plan.price)}</span>
            <span className="text-white/70"> a month</span>
          </p>
          <p className="text-white/70 mt-1 text-sm text-pretty">
            {free
              ? "No monthly cost. You only pay when you get paid."
              : late
                ? "This month's payment has not gone through yet."
                : next
                  ? `Until ${day(billing.current_period_end)}, then ${next.name}.`
                  : `Renews ${day(billing.current_period_end)}${card ? ` with ${brand(card.brand)} ending ${card.last4}` : ""}.`}
          </p>
          {billing.has_portal && canManage && !late && (
            <div className="mt-6">
              <PortalButton label="Change card" variant="vault" />
            </div>
          )}
        </div>
        <div className="border-t border-white/12 pt-6 lg:border-t-0 lg:border-l lg:pt-0 lg:pl-10">
          <dl className="grid grid-cols-2 gap-x-10 big-text:grid-cols-1 big-text:gap-y-4">
            <Rate label="Card payments" value={rateText(rates.card, currency)} />
            <Rate label="jwallet balance" value={rateText(rates.wallet, currency)} />
          </dl>
          <p className="mt-3 text-xs text-white/70">
            {billing.custom_rates ? "Your own rates, agreed with us." : "What we take from each payment."}
          </p>
        </div>
      </div>
    </section>
  );
}

function Rate({ label, value }: { label: string; value: string }) {
  return (
    <div>
      <dt className="text-white/70 text-sm">{label}</dt>
      <dd className="tabular mt-1 text-xl font-semibold whitespace-nowrap md:text-2xl">{value}</dd>
    </div>
  );
}
