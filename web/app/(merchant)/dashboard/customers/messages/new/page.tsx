import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { Composer } from "@/components/customers/Composer";
import { ChevronLeft } from "@/components/icons";
import { WithMerchant } from "@/components/merchant/guard";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { Button } from "@/components/ui/button";
import { Card, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Skeleton } from "@/components/ui/skeleton";
import { ApiError } from "@/lib/edge";
import { merchantApi, type List, type PaymentLink } from "@/lib/merchant/api";
import { customerName, isGroup, isMoment, OPENERS, running, type CampaignReport, type CustomerDetail, type Draft, type Moment } from "@/lib/merchant/customers";
import type { RewardsReport } from "@/lib/merchant/rewards";
import { customersApi } from "@/lib/merchant/customersApi";
import { currentTeam } from "@/lib/team/api";
import { can } from "@/lib/team/team";

export const metadata: Metadata = { title: "Write a message" };

type SearchParams = Promise<Record<string, string | string[] | undefined>>;

export default function NewMessagePage({ searchParams }: { searchParams: SearchParams }) {
  return (
    <>
      <Button asChild variant="ghost" size="sm" className="-ml-2 w-fit">
        <Link href="/dashboard/customers/messages">
          <ChevronLeft /> Messages
        </Link>
      </Button>
      <Suspense fallback={<Skeleton aria-busy="true" aria-label="Loading" className="h-[40rem] rounded-[2rem]" />}>
        <WithMerchant>{() => Write(searchParams)}</WithMerchant>
      </Suspense>
    </>
  );
}

const TITLES: Record<Moment, [string, string]> = {
  first: ["After a first visit", "Write it once. Each new customer who has not been back gets it, and only once."],
  lapsed: ["When someone stops coming", "Write it once. Each customer who goes quiet gets it, and nobody twice for the same absence."],
  visits: ["When someone keeps coming", "Write it once. Each customer gets it after the visit you choose."],
};

const OPENER: Record<Moment, string> = { first: "again", lapsed: "miss", visits: "thanks" };
const BLANK = { link: "", visits: 10, days: 5, reward: true };

async function Write(searchParams: SearchParams) {
  const asked = await searchParams;
  const team = await currentTeam();
  const id = typeof asked.customer === "string" ? asked.customer : null;
  if (!can(team, id ? "customers.manage" : "account.manage")) {
    return <Refused title="Your role cannot write to customers" text="Ask an owner or admin of your team." />;
  }
  const [report, rewards, links] = await Promise.all([
    customersApi<CampaignReport>("customer_messages"),
    customersApi<RewardsReport>("rewards"),
    merchantApi<List<PaymentLink>>("/v1/payment_links?limit=100"),
  ]);
  const active = links.data.filter((link) => link.active).map(({ id, title }) => ({ id, title }));
  const shared = { shop: team.organisation.name, groups: report.groups, lapsedDays: report.lapsed_days, links: active, rewards: rewards.program !== null };

  if (id) {
    const found = await one(id);
    if (!found?.customer.reachable) {
      return <Refused title="You cannot write to this customer now" text="They have not agreed to messages, or heard from you in the last 7 days." />;
    }
    return <Page title={`Write to ${customerName(found.customer)}`} description="A thank-you or a personal word, from your shop." draft={{ kind: "one", id, name: found.customer.name }} start={opener("thanks")} {...shared} />;
  }
  if (isMoment(asked.automatic)) {
    const moment = asked.automatic;
    const now = running(report.campaigns, moment);
    const start = now ? { title: now.title, body: now.body, link: active.some(({ id }) => id === now.payment_link_id) ? now.payment_link_id! : "", visits: now.after_visits ?? 10, days: now.after_days ?? 5, reward: now.shows_reward } : opener(OPENER[moment]);
    const [title, description] = TITLES[moment];
    return <Page title={title} description={description} draft={{ kind: "automatic", moment }} start={start} {...shared} />;
  }
  const to = typeof asked.to === "string" && isGroup(asked.to) ? asked.to : "all";
  const start = to === "lapsed" ? opener("miss") : { title: "", body: "", ...BLANK };
  return <Page title="Write a message" description="It arrives as an email, and as a notification for those who turned them on." draft={{ kind: "group", to }} start={start} {...shared} />;

  function opener(which: string) {
    const { title, body } = OPENERS.find((o) => o.id === which)!;
    return { title, body: body(team.organisation.name), ...BLANK };
  }
}

async function one(id: string): Promise<CustomerDetail | null> {
  try {
    return await customersApi<CustomerDetail>(`customers/${encodeURIComponent(id)}`);
  } catch (error) {
    if (error instanceof ApiError && [400, 404].includes(error.status)) return null;
    throw error;
  }
}

function Page({ title, description, ...composer }: { title: string; description: string; draft: Draft } & React.ComponentProps<typeof Composer>) {
  return (
    <>
      <PageHeader title={title} description={description} />
      <Composer {...composer} />
    </>
  );
}

function Refused({ title, text }: { title: string; text: string }) {
  return (
    <Card>
      <CardHeader>
        <CardTitle>{title}</CardTitle>
        <CardDescription>{text}</CardDescription>
      </CardHeader>
    </Card>
  );
}
