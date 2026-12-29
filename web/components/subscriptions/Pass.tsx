import { Coin } from "@/components/brand/Coin";
import type { Plan } from "@/graphql/subscriptions";
import { formatMoney } from "@/lib/money";
import { includesText } from "@/lib/includes";
import { everyText, freeDays, includesOf, periodOf, type Mark } from "@/lib/subscriptions";

// A subscription as something you carry: the shop's coin, what it is, what it costs.
export function Pass({ shop, plan, badge, trial = false, children }: { shop: string; plan: Plan; badge?: Mark; trial?: boolean; children?: React.ReactNode }) {
  const includes = includesOf(plan);
  return (
    <section aria-label={plan.name} className="bg-brand ring-foil sheen rise-in relative isolate overflow-hidden rounded-[2rem] text-white">
      <div className="p-6 pb-7">
        <div className="flex items-center gap-3">
          <Coin name={shop} className="size-12 text-lg ring-2 ring-white/40" />
          <p className="min-w-0 flex-1 truncate font-medium">{shop}</p>
          {badge && (
            <span className="rounded-full bg-white/14 px-3 py-1 text-xs font-semibold whitespace-nowrap" data-testid="subscription-status">
              {badge.label}
            </span>
          )}
        </div>
        <h1 id="pass-title" tabIndex={-1} className="font-display mt-8 text-[2.2rem] leading-[1.08] text-balance break-words outline-none">
          {plan.name}
        </h1>
        {includes && <p className="mt-2 text-lg font-medium">{includesText(includes, periodOf(plan))}</p>}
        {plan.description && <p className="mt-2 text-[0.95rem] text-pretty text-white/80">{plan.description}</p>}
        <p className="mt-6 flex flex-wrap items-baseline gap-x-2">
          <span className="tabular text-4xl font-semibold tracking-tight">{formatMoney(plan.price)}</span>
          <span className="text-white/75">{everyText({ unit: plan.periodUnit, count: plan.periodCount })}</span>
        </p>
        {trial && <p className="mt-1.5 text-sm font-medium">First {freeDays(plan.trialDays)}</p>}
      </div>
      {children && <div className="border-t border-white/15 px-6 py-4 text-sm text-pretty text-white/85">{children}</div>}
    </section>
  );
}
