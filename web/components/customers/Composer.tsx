"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useActionState, useRef, useState } from "react";
import { toast } from "sonner";
import { sendMessage, setAutomatic } from "@/app/(merchant)/dashboard/customers/actions";
import { Form } from "@/components/Form";
import { Loader2 } from "@/components/icons";
import { FormError, useRequestKey } from "@/components/merchant/formState";
import { post } from "@/components/motion/post";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Switch } from "@/components/ui/switch";
import { Textarea } from "@/components/ui/textarea";
import type { ActionResult } from "@/lib/actionResult";
import { BODY_MAX, GROUP_TAB, GROUPS, OPENERS, sumGroups, TITLE_MAX, trouble, type Draft, type Group, type Groups } from "@/lib/merchant/customers";
import { plural } from "@/lib/merchant/format";
import { MessagePreview, NotificationPreview } from "./MessagePreview";
import { sendForm } from "@/lib/reach";

export type Start = { title: string; body: string; link: string; visits: number; days: number; reward: boolean };
const NO_LINK = "none";
const MESSAGES = "/dashboard/customers/messages";

// Writes to a group, to one customer, or a message that goes out by itself.
export function Composer({ shop, draft, groups, lapsedDays, links, rewards, start }: { shop: string; draft: Draft; groups: Groups; lapsedDays: number; links: { id: string; title: string }[]; rewards: boolean; start: Start }) {
  const router = useRouter();
  const [title, setTitle] = useState(start.title);
  const [body, setBody] = useState(start.body);
  const [link, setLink] = useState(start.link || NO_LINK);
  const [visits, setVisits] = useState(String(start.visits));
  const [days, setDays] = useState(String(start.days));
  const [reward, setReward] = useState(start.reward);
  const [to, setTo] = useState<Group | "all">(draft.kind === "group" ? draft.to : "all");
  const [asking, setAsking] = useState<FormData | null>(null);
  const [shown, setShown] = useState(false);
  const automatic = draft.kind === "automatic";
  const readers = draft.kind === "one" ? 1 : sumGroups(groups, "reachable", to);
  const wrong = trouble(title, body);
  const people = draft.kind === "one" ? (draft.name ?? "them") : plural(readers, "customer");
  const done = draft.kind === "one" ? `/dashboard/customers/${draft.id}` : MESSAGES;

  const [state, submit, pending] = useActionState<ActionResult, FormData>(async (previous, form) => {
    const result = await sendForm(automatic ? setAutomatic : sendMessage, previous, form);
    setAsking(null);
    if (result?.ok) {
      toast.success(automatic ? "Saved. It goes out by itself from now on." : `Sent to ${people}`);
      if (!automatic) post({ slip: title, shop });
      router.replace(done);
    }
    return result;
  }, null);
  const send = useRequestKey(state, submit);
  const formId = useRef<HTMLFormElement>(null);

  return (
    <div className="grid grid-cols-1 items-start gap-8 xl:grid-cols-[minmax(0,1fr)_23rem]">
      <Form
        ref={formId}
        className="grid min-w-0 gap-7"
        action={(form) => {
          setShown(true);
          if (wrong) return;
          if (automatic) send(form);
          else setAsking(form);
        }}
      >
        {draft.kind === "group" && <Audience groups={groups} value={to} onChange={setTo} />}
        {draft.kind === "one" && <input type="hidden" name="customer_id" value={draft.id} />}
        {automatic && <input type="hidden" name="moment" value={draft.moment} />}
        <input type="hidden" name="audience" value={draft.kind === "one" ? "one" : to} />
        <input type="hidden" name="payment_link_id" value={link === NO_LINK ? "" : link} />
        {automatic && draft.moment === "visits" && (
          <div className="grid gap-2">
            <Label htmlFor="after-visits">After how many visits</Label>
            <Input id="after-visits" name="after_visits" type="number" inputMode="numeric" min={2} max={100} value={visits} onChange={(event) => setVisits(event.target.value)} className="h-11 w-28" required />
          </div>
        )}
        {automatic && draft.moment === "first" && (
          <div className="grid gap-2">
            <Label htmlFor="after-days">How many days after the first visit</Label>
            <Input id="after-days" name="after_days" type="number" inputMode="numeric" min={2} max={30} value={days} onChange={(event) => setDays(event.target.value)} className="h-11 w-28" required />
          </div>
        )}
        <fieldset className="grid gap-4">
          <legend className="mb-3 text-sm font-medium">Message</legend>
          <div className="flex flex-wrap gap-2">
            {OPENERS.map((opener) => (
              <Button
                key={opener.id}
                type="button"
                size="sm"
                variant="outline"
                onClick={() => {
                  setTitle(opener.title);
                  setBody(opener.body(shop));
                }}
              >
                {opener.label}
              </Button>
            ))}
          </div>
          <div className="grid gap-2">
            <Label htmlFor="title">Title</Label>
            <Input id="title" name="title" value={title} onChange={(event) => setTitle(event.target.value)} maxLength={TITLE_MAX} autoComplete="off" className="h-11" />
          </div>
          <div className="grid gap-2">
            <Label htmlFor="body">Words</Label>
            <Textarea id="body" name="body" value={body} onChange={(event) => setBody(event.target.value)} maxLength={BODY_MAX} className="min-h-32" />
            <p className="text-muted-foreground flex justify-between gap-4 text-xs">
              <span>It opens with their first name, so start with what you want to say.</span>
              <span className="tabular shrink-0">
                {body.length} of {BODY_MAX}
              </span>
            </p>
          </div>
          {rewards && (
            <label className="flex cursor-pointer items-center justify-between gap-4">
              <span className="text-sm">
                <span className="block font-medium">Remind them of their reward</span>
                <span className="text-muted-foreground block text-pretty">Each customer reads what they have waiting. Nothing is added for those who have none.</span>
              </span>
              <Switch name="shows_reward" checked={reward} onCheckedChange={setReward} />
            </label>
          )}
          {links.length > 0 && (
            <div className="grid gap-2">
              <Label htmlFor="link">Button</Label>
              <Select value={link} onValueChange={setLink}>
                <SelectTrigger id="link" className="h-11! w-full">
                  <SelectValue />
                </SelectTrigger>
                <SelectContent>
                  <SelectItem value={NO_LINK}>No button</SelectItem>
                  {links.map(({ id, title: name }) => (
                    <SelectItem key={id} value={id}>
                      Opens your payment link: {name}
                    </SelectItem>
                  ))}
                </SelectContent>
              </Select>
            </div>
          )}
        </fieldset>
        {shown && wrong && (
          <p role="alert" className="text-destructive text-sm font-medium">
            {wrong}
          </p>
        )}
        <FormError state={state} />
        <div className="flex flex-wrap items-center gap-3">
          <Button type="submit" size="lg" disabled={pending || (!automatic && readers === 0)}>
            {pending && <Loader2 className="animate-spin" />}
            {automatic ? "Turn on" : `Send to ${people}`}
          </Button>
          <Button asChild variant="ghost" size="lg">
            <Link href={done}>Cancel</Link>
          </Button>
        </div>
        <p className="text-muted-foreground -mt-3 text-sm text-pretty">{footnote(draft, readers, lapsedDays)}</p>
      </Form>
      <div className="grid min-w-0 grid-cols-1 gap-3 xl:sticky xl:top-8">
        <h2 className="mb-1 text-[1.15rem] font-semibold tracking-tight">What they get</h2>
        <NotificationPreview shop={shop} title={title} />
        <MessagePreview shop={shop} name={draft.kind === "one" ? draft.name : "Ana"} title={title} body={body} reward={rewards && reward} button={link !== NO_LINK} />
      </div>
      <Dialog open={asking !== null} onOpenChange={(open) => !open && !pending && setAsking(null)}>
        <DialogContent className="sm:max-w-md">
          <DialogHeader>
            <DialogTitle>Send to {people}?</DialogTitle>
            <DialogDescription>It goes out now and cannot be taken back. {draft.kind === "one" ? "They" : "The same people"} will not hear from you again for a week.</DialogDescription>
          </DialogHeader>
          <DialogFooter>
            <Button variant="outline" disabled={pending} onClick={() => setAsking(null)}>
              Not yet
            </Button>
            <Button disabled={pending} onClick={() => formId.current && send(new FormData(formId.current))}>
              {pending && <Loader2 className="animate-spin" />}
              Send now
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </div>
  );
}

function footnote(draft: Draft, readers: number, lapsedDays: number): string {
  if (draft.kind === "automatic") {
    const when =
      draft.moment === "lapsed"
        ? `Each customer who agreed gets it once they have been away for ${lapsedDays} days, at the time of day they last came in.`
        : draft.moment === "first"
          ? "Each new customer who agreed gets it at the time of day they came in, unless they have been back before then."
          : "Each customer who agreed gets it about an hour after that visit.";
    return `${when} It starts with the people this happens to from now on, never those it already happened to.`;
  }
  if (draft.kind === "group" && readers === 0) return "Nobody in this group can get a message now. They have not agreed to it, or heard from you in the last 7 days.";
  return "Only people who agreed to hear from you get it, and nobody more than once a week.";
}

function Audience({ groups, value, onChange }: { groups: Groups; value: Group | "all"; onChange: (group: Group | "all") => void }) {
  return (
    <fieldset>
      <legend className="mb-3 text-sm font-medium">To</legend>
      <div className="grid gap-2 sm:grid-cols-2">
        {(["all", ...GROUPS] as const).map((group) => {
          const count = sumGroups(groups, "count", group);
          const readers = sumGroups(groups, "reachable", group);
          return (
            <label
              key={group}
              className="has-checked:border-primary has-checked:ring-primary has-focus-visible:ring-ring/50 bg-card flex cursor-pointer items-baseline justify-between gap-3 rounded-2xl border px-4 py-3 has-checked:ring-1 has-focus-visible:ring-[3px] first:sm:col-span-2"
            >
              <input type="radio" name="group" className="sr-only" checked={value === group} onChange={() => onChange(group)} />
              <span className="font-medium">{group === "all" ? "Everyone who agreed" : GROUP_TAB[group]}</span>
              <span className="text-muted-foreground text-sm">
                <span className="text-foreground tabular font-semibold">{readers}</span> of {count}
              </span>
            </label>
          );
        })}
      </div>
      <p className="text-muted-foreground mt-2 text-xs">The first number can get a message today. The rest have not agreed, or heard from you this week.</p>
    </fieldset>
  );
}
