import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { ArtIcon } from "@/components/art-icons";
import { Records } from "@/components/merchant/Records";
import { StatusBadge } from "@/components/StatusBadge";
import { WithTill } from "@/components/till/guard";
import { TillPage } from "@/components/till/TillPage";
import { Time } from "@/components/Time";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import type { List } from "@/lib/merchant/api";
import { restMoney } from "@/lib/merchant/format";
import { currentTeamOrNull } from "@/lib/team/api";
import { can } from "@/lib/team/team";
import { tillApi } from "@/lib/till/api";
import { linesText, refundState, takenText } from "@/lib/till/sale";
import type { Sale } from "@/lib/till/types";

export const metadata: Metadata = { title: "Sales" };

type SearchParams = Promise<Record<string, string | string[] | undefined>>;

export default function SalesPage({ searchParams }: { searchParams: SearchParams }) {
  return (
    <TillPage
      title="Sales"
      description="Everything paid at the counter, newest first."
      action={
        <Suspense fallback={null}>
          <EndTheDay />
        </Suspense>
      }
    >
      <Suspense fallback={<Skeleton className="h-[32rem] rounded-3xl" />}>
        <WithTill>{(team) => Sales(team.merchantId, searchParams)}</WithTill>
      </Suspense>
    </TillPage>
  );
}

async function EndTheDay() {
  const team = await currentTeamOrNull();
  if (!team || !can(team, "till.sell")) return null;
  return (
    <Button asChild variant="outline">
      <Link href="/till/close">End the day</Link>
    </Button>
  );
}

async function Sales(merchantId: string, searchParams: SearchParams) {
  const { after } = await searchParams;
  const query = new URLSearchParams({ limit: "50", ...(typeof after === "string" ? { starting_after: after } : {}) });
  const { data: sales, has_more: more } = await tillApi<List<Sale>>(`/sales?${query}`, merchantId);
  if (sales.length === 0) {
    return (
      <div className="surface flex flex-col items-center px-6 py-14 text-center">
        <ArtIcon name="receipt" className="mb-4 size-28" />
        <h2 className="font-display text-2xl">{after ? "That was all of them" : "No sales yet"}</h2>
        <p className="text-muted-foreground mt-2 max-w-sm text-pretty">Sales show here the moment a customer pays.</p>
      </div>
    );
  }
  return (
    <>
      <div className="surface overflow-hidden">
        <Records
          what="Sold"
          whenLabel="Paid"
          rows={sales.map((sale) => ({
            id: sale.id,
            href: `/till/sales/${sale.id}`,
            name: linesText(sale),
            note: takenText(sale),
            status: <StatusBadge status={refundState(sale) ?? "paid"} label={refundState(sale) === "part_refunded" ? "Part refunded" : undefined} />,
            when: <Time at={sale.paid} />,
            amount: restMoney(sale.total, sale.currency),
          }))}
        />
      </div>
      {more && (
        <Button asChild variant="outline">
          <Link href={`/till/sales?after=${sales.at(-1)!.id}`}>Older sales</Link>
        </Button>
      )}
    </>
  );
}
