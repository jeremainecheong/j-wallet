import type { Metadata } from "next";
import { notFound, redirect } from "next/navigation";
import { ReceiptCoin, ReceiptPaper } from "@/components/buyer/ReceiptPaper";
import { ArrowLeft } from "@/components/icons";
import { BackLink } from "@/components/shell/BackTo";
import { Soon } from "@/components/shell/Soon";
import { closingPlace, closingRows } from "@/components/till/ClosingFigures";
import { WithTill } from "@/components/till/guard";
import { PrintButton } from "@/components/till/PrintButton";
import { TillPage } from "@/components/till/TillPage";
import { Skeleton } from "@/components/ui/skeleton";
import { ApiError } from "@/lib/edge";
import { restMoney } from "@/lib/merchant/format";
import { seesTakings, type Team } from "@/lib/team/team";
import { tillApi } from "@/lib/till/api";
import type { Closing } from "@/lib/till/types";

export const metadata: Metadata = { title: "Closed day" };

type Params = Promise<{ id: string }>;

export default function ClosingPage({ params }: { params: Params }) {
  return (
    <TillPage
      title="Closed day"
      action={
        <BackLink href="/till/day/closings" className="text-muted-foreground hover:text-foreground inline-flex items-center gap-2 text-sm print:hidden">
          <ArrowLeft className="size-4" aria-hidden /> All closed days
        </BackLink>
      }
    >
      <Soon fallback={<Skeleton className="h-[36rem] w-full max-w-sm rounded-[1.75rem]" />}>
        <WithTill>{(team) => Details(team, params)}</WithTill>
      </Soon>
    </TillPage>
  );
}

async function Details(team: Team, params: Params) {
  if (!seesTakings(team)) redirect("/till");
  const { id } = await params;
  const closing = await tillApi<Closing>(`/closings/${encodeURIComponent(id)}`, team.merchantId).catch((error: unknown) => {
    if (error instanceof ApiError && error.status === 404) return null;
    throw error;
  });
  if (!closing?.money) notFound();
  const money = (minor: number) => restMoney(minor, closing.currency);
  const shop = team.organisation.name;
  return (
    <div className="grid grid-cols-[minmax(0,1fr)] items-start gap-x-14 gap-y-10 md:grid-cols-[minmax(0,24rem)_minmax(0,1fr)]">
      <ReceiptPaper name={closingPlace(closing, shop)} coin={<ReceiptCoin name={shop} />} amount={money(closing.money.taken)} rows={closingRows(closing)} reference={`Day ${closing.number}`} />
      <div className="space-y-6">
        <section>
          <h2 className="font-display text-2xl">Who sold</h2>
          {closing.money.people.length === 0 ? (
            <p className="text-muted-foreground mt-4 border-t pt-4">Nobody. There were only refunds.</p>
          ) : (
            <ul className="mt-4 divide-y border-y">
              {closing.money.people.map((person, i) => (
                <li key={i} className="flex items-baseline justify-between gap-4 py-3.5">
                  <span className="min-w-0">
                    <span className="font-medium break-words">{person.name ?? "Someone who left the team"}</span>
                    <span className="text-muted-foreground block text-sm">
                      {person.sales} {person.sales === 1 ? "sale" : "sales"}
                      {person.tips > 0 && `, ${money(person.tips)} in tips`}
                    </span>
                  </span>
                  <span className="tabular shrink-0 font-medium">{money(person.amount)}</span>
                </li>
              ))}
            </ul>
          )}
        </section>
        <PrintButton />
        <p className="text-muted-foreground max-w-sm text-sm text-pretty print:hidden">These totals never change. A refund you give later counts on the day you give it.</p>
      </div>
    </div>
  );
}
