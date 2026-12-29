import Link from "next/link";
import { BigCoin } from "@/components/brand/Coin";
import { Check, ChevronRight } from "@/components/icons";
import { merchantApi, type List, type PaymentLink } from "@/lib/merchant/api";
import type { RewardsReport } from "@/lib/merchant/rewards";
import { asBuyersSee } from "@/lib/merchant/rewards";
import { offerText } from "@/lib/rewards";
import { currentTeam, teamApi } from "@/lib/team/api";
import { can } from "@/lib/team/team";
import { cn } from "@/lib/utils";

const quietly = <T,>(asked: Promise<T>): Promise<T | null> => asked.catch(() => null);

// A shop with no orders yet: what to do, in the order that brings a first customer back. Steps already taken are ticked.
export async function FirstSteps({ order }: { order: React.ReactNode }) {
  const team = await currentTeam();
  const [report, links] = await Promise.all([
    quietly(teamApi<RewardsReport>(`/app/organisations/${team.organisation.id}/rewards?merchant_id=${team.merchantId}`)),
    quietly(merchantApi<List<PaymentLink>>("/v1/payment_links?limit=1")),
  ]);
  const reward = report?.program;
  const steps = [
    ...(reward || can(team, "account.manage")
      ? [{ href: "/dashboard/rewards", title: "Choose what regulars get", body: reward ? offerText(asBuyersSee(reward)) : "A free drink after so many visits, or money back on each one.", done: Boolean(reward) }]
      : []),
    { href: "/dashboard/links", title: "Make a code for your counter", body: "Name a price, or let customers type it. Then print the poster.", done: Boolean(links?.data.length) },
    { href: "/till", title: "Ring up a test sale", body: "Open the till, add a drink, and pay it from your own phone.", done: false },
  ];
  const next = steps.findIndex((step) => !step.done);
  return (
    <section aria-labelledby="first-steps" className="rise-in grid gap-10 md:grid-cols-[1fr_1.35fr] md:items-center md:gap-14" style={{ "--i": 1 } as React.CSSProperties}>
      <div className="max-md:flex max-md:items-center max-md:gap-5">
        <BigCoin name={team.organisation.name} className="@container w-24 shrink-0 md:w-48" />
        <div className="md:mt-8">
          <h2 id="first-steps" className="font-display text-2xl leading-[1.1] text-balance md:text-3xl">
            Get your first regular
          </h2>
          <p className="text-muted-foreground mt-2 max-w-sm text-pretty">This is your stamp. Customers collect it each time they pay. Everything here is a test, so no real money moves.</p>
        </div>
      </div>
      <div>
        <ol className="surface divide-y px-4">
          {steps.map(({ href, title, body, done }, i) => (
            <li key={href}>
              <Link href={href} className="pressable focus-visible:ring-ring/50 group flex items-center gap-4 rounded-xl py-5 outline-none focus-visible:ring-[3px]">
                <span
                  className={cn(
                    "tabular grid size-9 shrink-0 place-items-center rounded-full border-[1.5px] text-sm font-semibold",
                    done || i === next ? "bg-foreground text-background border-foreground" : "border-foreground/30",
                  )}
                >
                  {done ? <Check className="size-5" aria-label="Done" role="img" /> : i + 1}
                </span>
                <span className="min-w-0 flex-1">
                  <span className="block font-medium">{title}</span>
                  <span className="text-muted-foreground block text-sm text-pretty">{body}</span>
                </span>
                <ChevronRight className="text-muted-foreground size-5 shrink-0 transition-transform group-hover:translate-x-0.5" aria-hidden />
              </Link>
            </li>
          ))}
        </ol>
        <div className="text-muted-foreground mt-5 flex flex-wrap items-center gap-3 px-4 text-sm">
          Selling something else first? {order}
        </div>
      </div>
    </section>
  );
}
