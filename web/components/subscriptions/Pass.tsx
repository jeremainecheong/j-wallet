import Image from "next/image";
import { ShopMark } from "@/components/brand/ShopMark";
import { shopColours } from "@/components/rewards/ShopPanel";
import type { Plan } from "@/graphql/subscriptions";
import { formatMoney } from "@/lib/money";
import { includesText } from "@/lib/includes";
import { shopPhoto } from "@/lib/shopPhoto";
import { everyText, freeDays, includesOf, periodOf, type Mark } from "@/lib/subscriptions";

// A subscription as something you carry, in the shop's colours: what it is, what is in it, what it costs. left is how many of
// what it includes are still there, for the one who has it. photo puts the kind of shop above it, where there is room.
export function Pass({
  shop,
  plan,
  badge,
  trial = false,
  left,
  photo = false,
  heading: Heading = "h1",
  children,
}: {
  shop: string;
  plan: Plan;
  badge?: Mark;
  trial?: boolean;
  left?: number;
  photo?: boolean;
  heading?: "h1" | "h2";
  children?: React.ReactNode;
}) {
  const includes = includesOf(plan);
  const picture = photo ? shopPhoto(shop) : null;
  const stamps = includes && includes.every !== "day" && includes.count > 1 && includes.count <= 12 && left !== undefined ? includes.count : 0;
  return (
    <section aria-label={plan.name} className="rise-in @container overflow-clip rounded-[1.75rem] shadow-[inset_0_0_0_1px_color-mix(in_srgb,currentColor_12%,transparent)]" style={shopColours(shop)}>
      {picture && <Image src={picture} width={1000} height={1250} sizes="(min-width: 64rem) 36rem, 1px" alt="" className="h-72 w-full object-cover object-[50%_35%] max-lg:hidden" />}
      <div className="p-6 @lg:p-9">
        <div className="flex items-center gap-3.5">
          <ShopMark name={shop} className="size-12 text-xl" />
          <p className="line-clamp-2 min-w-0 flex-1 text-[1.05rem] leading-snug font-semibold text-balance break-words">{shop}</p>
          {badge && (
            <span className="rounded-full border border-current/35 px-3 py-1 text-sm font-semibold whitespace-nowrap" data-testid="subscription-status">
              {badge.label}
            </span>
          )}
        </div>
        <Heading id="pass-title" tabIndex={-1} className="font-display mt-8 text-[2.5rem] leading-[1.02] text-balance break-words outline-none @lg:text-[3.5rem]">
          {plan.name}
        </Heading>
        {includes && <p className="mt-3 text-lg font-medium">{includesText(includes, periodOf(plan))}</p>}
        {stamps > 0 && (
          <div role="img" aria-label={`${stamps - left!} of ${stamps} used`} className="mt-5 flex flex-wrap gap-2">
            {Array.from({ length: stamps }, (_, i) =>
              i < stamps - left! ? (
                <ShopMark key={i} name={shop} className="size-11 text-lg" />
              ) : (
                <span key={i} className="grid size-11 place-items-center rounded-[28%] border-[1.5px] border-dashed border-current/35 text-sm font-medium">
                  <span className="opacity-75">{i + 1}</span>
                </span>
              ),
            )}
          </div>
        )}
        {plan.description && <p className="mt-3 max-w-prose text-pretty">{plan.description}</p>}
        <p className="mt-7 flex flex-wrap items-baseline gap-x-2.5">
          <span className="tabular text-[2.6rem] leading-none font-[650] tracking-[-0.045em] @lg:text-[3.25rem]">{formatMoney(plan.price)}</span>
          <span className="text-lg">{everyText({ unit: plan.periodUnit, count: plan.periodCount })}</span>
        </p>
        {trial && <p className="mt-2 font-semibold">First {freeDays(plan.trialDays)}</p>}
        {children && <div className="mt-7 space-y-5 border-t border-current/20 pt-6 empty:hidden">{children}</div>}
      </div>
    </section>
  );
}
