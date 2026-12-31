import type { Metadata } from "next";
import Link from "next/link";
import { redirect } from "next/navigation";
import { Suspense } from "react";
import { ArtIcon } from "@/components/art-icons";
import { ArrowLeft, ArrowRight } from "@/components/icons";
import { closingPlace } from "@/components/till/ClosingFigures";
import { WithTill } from "@/components/till/guard";
import { TillPage } from "@/components/till/TillPage";
import { Time } from "@/components/Time";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import type { List } from "@/lib/merchant/api";
import { restMoney } from "@/lib/merchant/format";
import { seesTakings, type Team } from "@/lib/team/team";
import { openTill, tillApi } from "@/lib/till/api";
import { registerName } from "@/lib/till/sale";
import type { Closing } from "@/lib/till/types";
import { cn } from "@/lib/utils";

export const metadata: Metadata = { title: "Closed days" };

type SearchParams = Promise<Record<string, string | string[] | undefined>>;

export default function ClosingsPage({ searchParams }: { searchParams: SearchParams }) {
  return (
    <TillPage
      title="Closed days"
      description="Each time a till was closed, and what it had taken."
      action={
        <Link href="/till/day" className="text-muted-foreground hover:text-foreground inline-flex items-center gap-2 text-sm">
          <ArrowLeft className="size-4" aria-hidden /> Day summary
        </Link>
      }
    >
      <Suspense fallback={<Skeleton className="h-[30rem] rounded-3xl" />}>
        <WithTill>{(team) => Closings(team, searchParams)}</WithTill>
      </Suspense>
    </TillPage>
  );
}

async function Closings(team: Team, searchParams: SearchParams) {
  if (!seesTakings(team)) redirect("/till");
  const asked = await searchParams;
  const [after, register] = [asked.after, asked.till].map((value) => (typeof value === "string" ? value : ""));
  const query = new URLSearchParams({ limit: "50", register, starting_after: after });
  const [{ data: closings, has_more: more }, { registers }] = await Promise.all([
    tillApi<List<Closing>>(`/closings?${query}`, team.merchantId),
    openTill(team.merchantId),
  ]);
  return (
    <>
      {registers.length > 1 && (
        <nav aria-label="Which till" className="-mx-1 flex gap-2 overflow-x-auto px-1 py-1">
          {[{ id: "", label: "All tills" }, ...registers.map((one) => ({ id: one.id, label: registerName(one) }))].map(({ id, label }) => (
            <Link
              key={id}
              href={id ? `/till/day/closings?till=${id}` : "/till/day/closings"}
              aria-current={id === register ? "page" : undefined}
              className={cn(
                "focus-visible:ring-ring/60 shrink-0 rounded-full border px-4 py-2 text-sm font-medium outline-none focus-visible:ring-[3px]",
                id === register && "bg-primary text-primary-foreground border-foreground",
              )}
            >
              {label}
            </Link>
          ))}
        </nav>
      )}
      {closings.length === 0 ? (
        <div className="surface flex flex-col items-center px-6 py-14 text-center">
          <ArtIcon name="receipt" className="mb-4 size-28" />
          <h2 className="font-display text-2xl">{after ? "That was all of them" : "No day closed yet"}</h2>
          <p className="text-muted-foreground mt-2 max-w-sm text-pretty">When the shop shuts, open the till and choose End the day. Its totals are kept here.</p>
        </div>
      ) : (
        <ul className="surface divide-y overflow-hidden">
          {closings.map((closing) => (
            <li key={closing.id} className="group relative flex items-center gap-4 px-5 py-4 md:px-6">
              <div className="min-w-0 flex-1">
                <Link
                  href={`/till/day/closings/${closing.id}`}
                  className="focus-visible:after:ring-ring/60 font-medium break-words outline-none after:absolute after:inset-0 focus-visible:after:ring-[3px] focus-visible:after:ring-inset"
                >
                  {closingPlace(closing, team.organisation.name)}
                </Link>
                <p className="text-muted-foreground mt-0.5 text-sm">
                  <Time at={closing.closed} />
                  {closing.closed_by && `, by ${closing.closed_by}`}
                </p>
              </div>
              <div className="shrink-0 text-right">
                <p className="tabular font-semibold">{restMoney(closing.money?.taken ?? 0, closing.currency)}</p>
                <p className="text-muted-foreground text-sm">
                  {closing.sales} {closing.sales === 1 ? "sale" : "sales"}
                </p>
              </div>
              <ArrowRight className="text-muted-foreground size-4 shrink-0 max-md:hidden" aria-hidden />
            </li>
          ))}
        </ul>
      )}
      {more && (
        <Button asChild variant="outline">
          <Link href={`/till/day/closings?${new URLSearchParams({ ...(register ? { till: register } : {}), after: closings.at(-1)!.id! })}`}>Earlier days</Link>
        </Button>
      )}
    </>
  );
}
