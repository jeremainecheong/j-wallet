import type { Metadata } from "next";
import Link from "next/link";
import { ArtIcon } from "@/components/art-icons";
import { CustomerFilters } from "@/components/customers/CustomerFilters";
import { CustomerList } from "@/components/customers/CustomerList";
import { CustomersPanel } from "@/components/customers/CustomersPanel";
import { FirstTimers } from "@/components/customers/FirstTimers";
import { LapsedDays } from "@/components/customers/LapsedDays";
import { Mail } from "@/components/icons";
import { WithMerchant } from "@/components/merchant/guard";
import { KeepFresh } from "@/components/merchant/KeepFresh";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { Soon } from "@/components/shell/Soon";
import { Can } from "@/components/team/Can";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import { customersUrl, groupMeaning, isGroup, type CustomerPage, type View } from "@/lib/merchant/customers";
import { customersApi } from "@/lib/merchant/customersApi";

export const metadata: Metadata = { title: "Customers" };

type SearchParams = Promise<Record<string, string | string[] | undefined>>;
const PAGE = 25;

export default function CustomersPage({ searchParams }: { searchParams: SearchParams }) {
  return (
    <>
      <PageHeader
        title="Customers"
        description="Who comes back, who stopped coming, and a way to reach the ones who said yes to it."
        actions={
          <Button asChild variant="outline">
            <Link href="/dashboard/customers/messages">
              <Mail /> Messages
            </Link>
          </Button>
        }
      />
      <Soon fallback={<CustomersSkeleton />}>
        <WithMerchant>{() => Customers(searchParams)}</WithMerchant>
      </Soon>
    </>
  );
}

async function Customers(searchParams: SearchParams) {
  const asked = await searchParams;
  const one = (name: string) => (typeof asked[name] === "string" ? asked[name] : undefined);
  const group = one("group");
  const sort = one("sort");
  const view: View = { group: isGroup(group) ? group : null, q: one("q")?.slice(0, 100) ?? "", sort: sort === "spent" || sort === "visits" ? sort : "recent" };
  const number = Math.max(1, Math.min(4000, Math.trunc(Number(one("page"))) || 1));
  const query = new URLSearchParams({ group: view.group ?? "", q: view.q, sort: view.sort, offset: String((number - 1) * PAGE) });
  const page = await customersApi<CustomerPage>(`customers?${query}`);
  const now = Math.floor(new Date().getTime() / 1000);

  if (page.total === 0) {
    return page.complete ? (
      <NoneYet />
    ) : (
      <>
        <KeepFresh />
        <Counting />
      </>
    );
  }
  return (
    <>
      {!page.complete && (
        <>
          <KeepFresh />
          <Counting />
        </>
      )}
      <FirstTimers page={page} />
      <CustomersPanel page={page} />
      <section aria-label="Customers" className="rise-in space-y-4" style={{ "--i": 2 } as React.CSSProperties}>
        <CustomerFilters key={view.group ?? "all"} view={view} groups={page.groups} contacts={page.contacts} />
        {view.group && (
          <p className="text-muted-foreground text-sm">
            {groupMeaning(view.group, page.lapsed_days)}{" "}
            {view.group === "lapsed" && (
              <Can permission="account.manage">
                <LapsedDays days={page.lapsed_days} />
              </Can>
            )}
          </p>
        )}
        {page.customers.length > 0 ? (
          <CustomerList customers={page.customers} now={now} />
        ) : (
          <div className="flex flex-col items-center px-6 py-12 text-center">
            <ArtIcon name="card" className="mb-3" />
            <p className="text-xl font-semibold tracking-tight">{view.q ? "No customers match" : "Nobody here at the moment"}</p>
            <p className="text-muted-foreground mt-1 max-w-sm text-sm text-pretty">
              {view.q && page.contacts ? "Names and emails can only be found for customers who share them with you." : "People move between groups as they come and go."}
            </p>
            <Button asChild variant="outline" className="mt-5">
              <Link href="/dashboard/customers">Show everyone</Link>
            </Button>
          </div>
        )}
        {(number > 1 || page.has_more) && (
          <nav aria-label="Pages" className="flex items-center justify-between gap-4">
            {number > 1 ? (
              <Button asChild variant="outline">
                <Link href={customersUrl(view, number - 1)}>Previous</Link>
              </Button>
            ) : (
              <span />
            )}
            <span className="text-muted-foreground text-sm">Page {number}</span>
            {page.has_more ? (
              <Button asChild variant="outline">
                <Link href={customersUrl(view, number + 1)}>Next</Link>
              </Button>
            ) : (
              <span />
            )}
          </nav>
        )}
        <p className="text-muted-foreground text-sm text-pretty">
          Everyone shows up with their visits. Names and emails appear when a customer shares them, which jwallet asks them once, after they pay.
        </p>
      </section>
    </>
  );
}

function Counting() {
  return (
    <p role="status" className="bg-accent rounded-[0.875rem] px-5 py-4 text-sm">
      We are still going through your older sales. The numbers here grow by themselves until that is done.
    </p>
  );
}

function NoneYet() {
  return (
    <div className="rise-in flex flex-col items-center px-6 py-14 text-center">
      <ArtIcon name="wallet" className="mb-5 size-40" />
      <h2 className="font-display text-[2.1rem] leading-[0.95]">Your customers show up here</h2>
      <p className="text-muted-foreground mt-2 max-w-md text-pretty">
        Anyone who pays you while signed in to jwallet is counted: how often they come, what they spend and when you last saw them. People who pay by card without an account are not.
      </p>
    </div>
  );
}

function CustomersSkeleton() {
  return (
    <div className="space-y-8" aria-busy="true" aria-label="Loading customers">
      <Skeleton className="h-[40rem] rounded-[1.75rem] sm:h-[28rem]" />
      <Skeleton className="h-96 rounded-3xl" />
    </div>
  );
}
