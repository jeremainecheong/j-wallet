import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { BigCoin } from "@/components/brand/Coin";
import { GroupBadge } from "@/components/customers/CustomerList";
import { Notes } from "@/components/customers/Notes";
import { ChevronLeft, Send } from "@/components/icons";
import { WithMerchant } from "@/components/merchant/guard";
import { Records } from "@/components/merchant/Records";
import { Figure, Figures, Stage } from "@/components/merchant/Stage";
import { StatusBadge } from "@/components/StatusBadge";
import { Time } from "@/components/Time";
import { Button } from "@/components/ui/button";
import { Card, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Skeleton } from "@/components/ui/skeleton";
import { money } from "@/lib/billing/plans";
import { ApiError } from "@/lib/edge";
import { customerName, groupMeaning, howOften, seconds, type CustomerDetail } from "@/lib/merchant/customers";
import { customersApi } from "@/lib/merchant/customersApi";
import { shortId } from "@/lib/merchant/format";
import { timeAgo } from "@/lib/merchant/orders";

export const metadata: Metadata = { title: "Customer" };

type Params = Promise<{ id: string }>;

export default function CustomerPage({ params }: { params: Params }) {
  return (
    <>
      <Button asChild variant="ghost" size="sm" className="-ml-2 w-fit">
        <Link href="/dashboard/customers">
          <ChevronLeft /> Customers
        </Link>
      </Button>
      <Suspense fallback={<Skeleton aria-busy="true" aria-label="Loading" className="h-[36rem] rounded-[1.75rem]" />}>
        <WithMerchant>{() => Customer(params)}</WithMerchant>
      </Suspense>
    </>
  );
}

async function Customer(params: Params) {
  let found: CustomerDetail;
  try {
    found = await customersApi<CustomerDetail>(`customers/${encodeURIComponent((await params).id)}`);
  } catch (error) {
    if (!(error instanceof ApiError && [400, 404].includes(error.status))) throw error;
    return (
      <Card>
        <CardHeader>
          <CardTitle>Customer not found</CardTitle>
          <CardDescription>They may belong to another business, or have closed their account.</CardDescription>
        </CardHeader>
      </Card>
    );
  }
  const { customer, visits, contacts } = found;
  const now = Math.floor(new Date().getTime() / 1000);
  const name = customerName(customer);
  return (
    <>
      <Stage aria-label={name}>
        <div className="flex items-center gap-5 p-6 md:gap-8 md:p-8">
          <BigCoin name={customer.name ?? customer.email ?? customer.code} className="@container w-24 shrink-0 md:w-36" />
          <div className="min-w-0">
            <h1 className="font-display text-3xl leading-[0.98] break-words md:text-[2.5rem]">{name}</h1>
            <p className="text-vault-muted mt-2 text-sm break-words">{(customer.name ? customer.email : customer.email && "Has not told jwallet their name.") ?? whyNoName(customer.shared, contacts)}</p>
            <div className="mt-4 flex flex-wrap items-center gap-3">
              <span className="[&>*]:border-white/20 [&>*]:bg-white/8 [&>*]:text-vault-foreground">
                <GroupBadge group={customer.group} />
              </span>
              <span className="text-vault-muted text-sm">{groupMeaning(customer.group, found.lapsed_days)}</span>
            </div>
          </div>
        </div>
        <Figures>
          <Figure label="Spent" value={money(customer.spent)} />
          <Figure label="Visits" value={customer.visits.toLocaleString("en-US")} />
          <Figure label="Comes" value={howOften(customer)} />
          <Figure label="Last visit" value={timeAgo(seconds(customer.last_visit_at), now)} />
        </Figures>
      </Stage>
      <div className="grid items-start gap-x-14 gap-y-10 lg:grid-cols-[minmax(0,1fr)_21rem]">
        <section aria-labelledby="visits" className="min-w-0 space-y-4">
          <h2 id="visits" className="font-display text-2xl">
            Visits
          </h2>
          <div>
            <Records
              what="When"
              whenLabel="Order"
              rows={visits.map((visit) => {
                const all = visit.returned_minor >= visit.paid.amount_minor && visit.returned_minor > 0;
                return {
                  id: visit.order_id,
                  href: `/dashboard/orders/${visit.order_id}`,
                  name: <Time at={seconds(visit.at)} />,
                  phoneNote: `Order ${shortId(visit.order_id)}`,
                  status: <StatusBadge status={all ? "refunded" : "paid"} label={all ? "Returned" : visit.returned_minor > 0 ? "Partly returned" : "Paid"} />,
                  when: shortId(visit.order_id),
                  amount: money(visit.paid),
                };
              })}
            />
          </div>
          {customer.visits > visits.length && <p className="text-muted-foreground text-sm">The latest {visits.length} visits.</p>}
        </section>
        <div className="space-y-10">
          <Messages found={found} />
          {contacts && <Notes customer={customer.id} notes={found.notes} />}
        </div>
      </div>
    </>
  );
}

function whyNoName(shared: boolean, contacts: boolean): string {
  if (shared && !contacts) return "Shares their name and email. Your role does not show them.";
  return "Has not shared who they are, so you see their visits and not their name.";
}

function Messages({ found: { customer, contacts, messages } }: { found: CustomerDetail }) {
  return (
    <section aria-label="Messages">
      <h2 className="font-display text-2xl">Messages</h2>
      {customer.reachable && contacts ? (
        <Button asChild className="mt-4 w-full">
          <Link href={`/dashboard/customers/messages/new?customer=${customer.id}`}>
            <Send /> Write to {customer.name ?? "them"}
          </Link>
        </Button>
      ) : (
        <p className="text-muted-foreground mt-2 text-pretty">
          {customer.messages
            ? contacts
              ? "They heard from you in the last 7 days. You can write again once a week has passed."
              : "They agreed to hear from you. Your role cannot write to them."
            : "They have not agreed to messages, so nobody can write to them from here."}
        </p>
      )}
      {messages.length > 0 && (
        <ul className="mt-5 divide-y border-t">
          {messages.map((message) => (
            <li key={message.id} className="py-4 last:pb-0">
              <p className="font-medium break-words">{message.title}</p>
              <p className="text-muted-foreground mt-0.5 text-sm">
                <Time at={seconds(message.sent_at)} day />
                {message.automatic && ", sent by itself"}
                {message.followed && <span className="text-foreground font-medium">. Came in within 14 days</span>}
              </p>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}
