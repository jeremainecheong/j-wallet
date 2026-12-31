import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { ArtIcon } from "@/components/art-icons";
import { AutomaticMessages } from "@/components/customers/AutomaticMessages";
import { ChevronLeft, Send } from "@/components/icons";
import { WithMerchant } from "@/components/merchant/guard";
import { SwitchedOff } from "@/components/merchant/SwitchedOff";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { Can } from "@/components/team/Can";
import { Time } from "@/components/Time";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import { money, shortMoney } from "@/lib/billing/plans";
import { audienceText, FOLLOW_DAYS, plural, seconds, sumGroups, type Campaign, type CampaignReport } from "@/lib/merchant/customers";
import { customersApi } from "@/lib/merchant/customersApi";
import { currentTeam } from "@/lib/team/api";
import { can } from "@/lib/team/team";

export const metadata: Metadata = { title: "Messages to customers" };

export default function MessagesPage() {
  return (
    <>
      <Button asChild variant="ghost" size="sm" className="-ml-2 w-fit">
        <Link href="/dashboard/customers">
          <ChevronLeft /> Customers
        </Link>
      </Button>
      <PageHeader
        title="Messages"
        description="Write to customers who agreed to hear from you, at most once a week each."
        actions={
          <Can permission="account.manage">
            <Button asChild>
              <Link href="/dashboard/customers/messages/new">
                <Send /> Write a message
              </Link>
            </Button>
          </Can>
        }
      />
      <SwitchedOff feature="customer_messages" />
      <Suspense fallback={<Skeleton aria-busy="true" aria-label="Loading" className="h-[34rem] rounded-[2rem]" />}>
        <WithMerchant>{() => Messages()}</WithMerchant>
      </Suspense>
    </>
  );
}

async function Messages() {
  const [team, report] = await Promise.all([currentTeam(), customersApi<CampaignReport>("customer_messages")]);
  const sent = report.campaigns.filter((campaign) => campaign.sent > 0);
  return (
    <>
      <Followed report={report} sent={sent} />
      <AutomaticMessages campaigns={report.campaigns} lapsedDays={report.lapsed_days} canManage={can(team, "account.manage")} />
      <section aria-labelledby="sent" className="rise-in space-y-4" style={{ "--i": 2 } as React.CSSProperties}>
        <h2 id="sent" className="font-display text-xl">
          Sent
        </h2>
        {sent.length > 0 ? (
          <ul className="surface divide-y overflow-hidden">
            {sent.map((campaign) => (
              <Sent key={campaign.id} campaign={campaign} />
            ))}
          </ul>
        ) : (
          <div className="surface flex flex-col items-center px-6 py-12 text-center">
            <ArtIcon name="mail" className="mb-3 size-28" />
            <p className="font-medium">Nothing sent yet</p>
            <p className="text-muted-foreground mt-1 max-w-sm text-sm text-pretty">Each message shows up here with how many people came in after it, and what they spent.</p>
          </div>
        )}
      </section>
    </>
  );
}

// What came after the messages. Says plainly that not all of it is because of them.
function Followed({ report, sent }: { report: CampaignReport; sent: Campaign[] }) {
  const total = (what: "sent" | "came_back") => sent.reduce((sum, campaign) => sum + campaign[what], 0);
  const currency = sent[0]?.sales.currency ?? "USD";
  const sales = { amount_minor: sent.reduce((sum, campaign) => sum + campaign.sales.amount_minor, 0), currency };
  return (
    <section aria-label="What followed" className="bg-vault ring-foil rise-in relative isolate overflow-hidden rounded-[2rem]" data-testid="messages-panel">
      <div className="p-6 md:p-8">
        <h2 className="text-vault-muted text-sm">Sales within {FOLLOW_DAYS} days of a message</h2>
        <p className="tabular mt-2 big-text:text-[12vw] text-[2.6rem] leading-none font-semibold tracking-tight md:text-[3.4rem]">{shortMoney(sales)}</p>
        <p className="text-vault-muted mt-3 max-w-xl text-sm text-pretty">
          {sent.length === 0
            ? "Send your first message and this shows what came after it."
            : `Less refunds, from your latest ${plural(sent.length, "message")}. Some of these customers would have come in anyway.`}
        </p>
      </div>
      <dl className="grid border-t border-white/12 max-sm:divide-y sm:grid-cols-3 sm:divide-x [&>*]:border-white/12">
        <Figure label="Delivered to" value={plural(total("sent"), "inbox", "inboxes")} />
        <Figure label="Came in after" value={plural(total("came_back"), "time")} />
        <Figure label="Can hear from you today" value={plural(sumGroups(report.groups, "reachable"), "customer")} />
      </dl>
    </section>
  );
}

function Figure({ label, value }: { label: string; value: string }) {
  return (
    <div className="px-6 py-5 max-sm:flex max-sm:items-baseline max-sm:justify-between max-sm:gap-4 md:px-8">
      <dt className="text-vault-muted text-sm">{label}</dt>
      <dd className="tabular text-xl font-semibold tracking-tight max-sm:text-right sm:mt-1">{value}</dd>
    </div>
  );
}

function Sent({ campaign }: { campaign: Campaign }) {
  return (
    <li className="px-5 py-4 md:flex md:items-center md:gap-6 md:px-6">
      <div className="min-w-0 flex-1">
        <p className="font-medium break-words">{campaign.title}</p>
        <p className="text-muted-foreground mt-0.5 text-sm">
          {campaign.customer_id ? (
            <Link href={`/dashboard/customers/${campaign.customer_id}`} className="underline underline-offset-4">
              {audienceText(campaign)}
            </Link>
          ) : (
            audienceText(campaign)
          )}
          , <Time at={seconds(campaign.last_sent_at ?? campaign.created_at)} day />
          {campaign.status === "sending" && ", still going out"}
          {campaign.status === "on" && ", goes out by itself"}
        </p>
      </div>
      <dl className="flex flex-wrap gap-x-6 gap-y-3 text-sm max-md:mt-3 md:grid md:w-80 md:shrink-0 md:grid-cols-3 md:gap-4 md:text-right">
        <Column label="Sent" value={campaign.sent.toLocaleString("en-US")} />
        <Column label="Came in" value={campaign.came_back.toLocaleString("en-US")} />
        <Column label="Sales" value={money(campaign.sales)} />
      </dl>
    </li>
  );
}

function Column({ label, value }: { label: string; value: string }) {
  return (
    <div>
      <dt className="text-muted-foreground text-xs">{label}</dt>
      <dd className="tabular font-semibold">{value}</dd>
    </div>
  );
}
