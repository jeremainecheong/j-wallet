import Image from "next/image";
import Link from "next/link";
import { ShopMark } from "@/components/brand/ShopMark";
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
export async function FirstSteps() {
  const team = await currentTeam();
  const [report, links] = await Promise.all([
    quietly(teamApi<RewardsReport>(`/app/organisations/${team.organisation.id}/rewards?merchant_id=${team.merchantId}`)),
    quietly(merchantApi<List<PaymentLink>>("/v1/payment_links?limit=1")),
  ]);
  const reward = report?.program;
  const steps = [
    ...(reward || can(team, "account.manage")
      ? [{ href: "/dashboard/rewards", title: "Choose what regulars get", body: reward ? offerText(asBuyersSee(reward)) : "A free visit after so many, or money back on each one.", done: Boolean(reward) }]
      : []),
    { href: "/dashboard/links", title: "Make a code for your counter", body: "Name a price, or let customers type it. Then print the poster.", done: Boolean(links?.data.length) },
    { href: "/till", title: "Ring up a test sale", body: "Open the till, add something you sell, and pay it from your own phone.", done: false },
  ];
  const next = steps.findIndex((step) => !step.done);
  return (
    <section aria-labelledby="first-steps" className="rise-in grid gap-x-14 gap-y-8 md:grid-cols-[1fr_1.35fr] md:items-center" style={{ "--i": 1 } as React.CSSProperties}>
      <div className="relative aspect-[3/2] overflow-hidden rounded-[1.25rem] md:aspect-[4/5]">
        <Image src="/art/photos/open-up.webp" alt="" fill sizes="(min-width: 768px) 30rem, 100vw" className="object-cover object-[50%_40%]" />
      </div>
      <div>
        <div className="flex items-start justify-between gap-6">
          <h2 id="first-steps" className="font-display text-[2.1rem] leading-[0.95] text-balance md:text-[2.75rem]">
            Get your first regular
          </h2>
          <ShopMark name={team.organisation.name} className="size-16 text-3xl md:size-20 md:text-4xl" />
        </div>
        <p className="text-muted-foreground mt-3 max-w-lg text-pretty">
          The mark beside this is yours. Customers collect it each time they pay. Everything here is a test, so no real money moves.
        </p>
        <ol className="mt-8 divide-y border-y">
          {steps.map(({ href, title, body, done }, i) => (
            <li key={href}>
              <Link href={href} className="pressable focus-visible:ring-ring/50 group flex items-center gap-4 rounded-lg py-5 outline-none focus-visible:ring-[3px]">
                <span
                  className={cn(
                    "tabular grid size-9 shrink-0 place-items-center rounded-full border-[1.5px] text-sm font-semibold",
                    done || i === next ? "bg-primary text-primary-foreground border-primary" : "border-foreground/30",
                  )}
                >
                  {done ? <Check className="size-5" aria-label="Done" role="img" /> : i + 1}
                </span>
                <span className="min-w-0 flex-1">
                  <span className="block text-lg font-semibold tracking-tight">{title}</span>
                  <span className="text-muted-foreground block text-pretty">{body}</span>
                </span>
                <ChevronRight className="text-muted-foreground size-5 shrink-0 transition-transform group-hover:translate-x-0.5" aria-hidden />
              </Link>
            </li>
          ))}
        </ol>
      </div>
    </section>
  );
}
