"use client";

import Link from "next/link";
import { stopAutomatic } from "@/app/(merchant)/dashboard/customers/actions";
import { Form } from "@/components/Form";
import { Loader2 } from "@/components/icons";
import { FormError } from "@/components/merchant/formState";
import { useToastAction } from "@/components/team/useToastAction";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { shortMoney } from "@/lib/billing/plans";
import { running, type Campaign, type Moment as When } from "@/lib/merchant/customers";
import { plural } from "@/lib/merchant/format";

const WORDS = [
  { moment: "first", title: "After a first visit", idea: () => "A hello to each new customer who has not been back, five days later or whenever you like." },
  { moment: "lapsed", title: "When someone stops coming", idea: (days: number) => `A short hello to each customer who has been away for ${days} days.` },
  { moment: "visits", title: "When someone keeps coming", idea: () => "A thank-you after their tenth visit, or whichever number you like." },
] as const;

// Three messages worth having on: write them once and they find their moment.
export function AutomaticMessages({ campaigns, lapsedDays, canManage }: { campaigns: Campaign[]; lapsedDays: number; canManage: boolean }) {
  return (
    <section aria-labelledby="automatic" className="rise-in space-y-4" style={{ "--i": 1 } as React.CSSProperties}>
      <h2 id="automatic" className="font-display text-2xl">
        Sent for you
      </h2>
      <div className="grid gap-x-10 gap-y-8 lg:grid-cols-3">
        {WORDS.map(({ moment, title, idea }) => (
          <Moment key={moment} moment={moment} title={title} idea={idea(lapsedDays)} campaign={running(campaigns, moment)} canManage={canManage} />
        ))}
      </div>
    </section>
  );
}

function Moment({ moment, title, idea, campaign, canManage }: { moment: When; title: string; idea: string; campaign: Campaign | null; canManage: boolean }) {
  const [stopped, stop, stopping] = useToastAction(stopAutomatic, "Turned off");
  const write = `/dashboard/customers/messages/new?automatic=${moment}`;
  return (
    <article className="flex flex-col border-t pt-5" data-testid={`automatic-${moment}`}>
      <div className="flex items-center justify-between gap-3">
        <h3 className="font-semibold">{title}</h3>
        <Badge variant={campaign ? "success" : "outline"}>{campaign ? "On" : "Off"}</Badge>
      </div>
      {campaign ? (
        <>
          <div className="bg-accent mt-4 rounded-[1.25rem] p-5">
            <p className="font-display text-xl leading-[1.1] break-words">{campaign.title}</p>
            <p className="mt-2 line-clamp-4 text-sm break-words whitespace-pre-line">{campaign.body}</p>
            {campaign.shows_reward && <p className="text-muted-foreground mt-2 text-sm">With the reward they have waiting.</p>}
          </div>
          <p className="text-muted-foreground mt-4 text-sm text-pretty">
            {campaign.sent === 0
              ? "Nobody has reached this moment yet."
              : campaign.came_back === 0
                ? `${plural(campaign.sent, "message")} sent. Nobody has come in after one yet.`
                : `${plural(campaign.sent, "message")} sent, ${plural(campaign.came_back, "customer")} came in after, ${shortMoney(campaign.sales)} in sales.`}
          </p>
        </>
      ) : (
        <p className="text-muted-foreground mt-2 text-pretty">{idea}</p>
      )}
      {canManage && (
        <div className="mt-auto pt-5">
          <FormError state={stopped} />
          <Form action={stop} className="flex flex-wrap gap-2">
            <input type="hidden" name="moment" value={moment} />
            <Button asChild size="sm" variant={campaign ? "outline" : "default"}>
              <Link href={write}>{campaign ? "Change" : "Write it"}</Link>
            </Button>
            {campaign && (
              <Button type="submit" size="sm" variant="ghost" disabled={stopping}>
                {stopping && <Loader2 className="animate-spin" />}
                Turn off
              </Button>
            )}
          </Form>
        </div>
      )}
    </article>
  );
}
