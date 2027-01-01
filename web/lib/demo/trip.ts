// One payment on its way through every part of jwallet, as ruby/demo's Trip reports it, and the story the map tells of it.
import type { PlaceId } from "./map";

export const WAYS = ["card", "balance"] as const;
export type Way = (typeof WAYS)[number];

/** What a service said about its part. Times are milliseconds since Pay was pressed. */
export type Span = { service: string; name: string; from: number; to: number; failed: boolean; facts: Record<string, string | number | boolean> };
/** What a part that says nothing itself left in the database. */
export type Mark = { kind: "booked" | "sealed" | "stripe" | "told" | "mailed"; at: number; lines?: number[]; entry?: number; status?: number };
export type TripWire = { id: string; way: Way; order_id: string; item: string; amount: number; /** Unix seconds. */ at: number; over: boolean; spans: Span[]; marks: Mark[] };

export type Step = {
  key: string;
  /** Where the payment goes in this step, one part after the other. */
  way: PlaceId[];
  at: number;
  took: number;
  title: string;
  text: string;
  /** It happens once the money has moved and nobody waits for it. */
  after?: boolean;
};

export function timed(ms: number): string {
  if (ms < 0.05) return "0 ms";
  if (ms < 9.95) return `${ms.toFixed(1)} ms`;
  return ms < 999.5 ? `${Math.round(ms)} ms` : `${(ms / 1000).toFixed(1)} s`;
}

const dollars = (minor: number) => `$${(Math.abs(minor) / 100).toFixed(2)}`;

/** The steps of a payment in the order they really happened. A part that did not report is left out, never made up. One that is not over yet has the steps heard of so far. */
export function tell({ way, amount, over, spans, marks }: TripWire): Step[] {
  const span = (service: string, name: string) => spans.find((one) => one.service === service && one.name.startsWith(name));
  const mark = (kind: Mark["kind"]) => marks.find((one) => one.kind === kind);
  const steps: Step[] = [];
  const add = (step: Step) => steps.push({ ...step, at: Math.max(0, step.at), took: Math.max(0, step.took) });

  const request = span("edge-api", "POST /graphql");
  // While it is on its way, this much is certain.
  if (request || !over) add({ key: "press", way: ["you", "web", "api"], at: 0, took: request?.from ?? 0, title: "You press Pay", text: "The website passes it on with a key of its own. Press twice, and you still pay once." });

  const asked = span("edge-api", "redis ");
  if (asked) add({ key: "limits", way: ["api", "redis"], at: asked.from, took: asked.to - asked.from, title: "Asking too often?", text: "Redis keeps count for every address. You are fine." });

  // The transaction that moved the money: the one in core that was open when the entry was written.
  const booked = mark("booked");
  const saved = booked && spans.find(({ service, name, from, to }) => service === "core" && name === "db transaction" && from - 2 <= booked.at && booked.at <= to);

  if (way === "card") {
    const begun = span("core", "core CardPaymentsService/start_card_payment");
    if (begun) add({ key: "begun", way: ["api", "core", "database"], at: begun.from, took: begun.to - begun.from, title: "Core takes it on", text: "Price, shop and signs of fraud are checked, and the attempt is saved. No money has moved yet." });

    const workflow = span("edge-api", "StartWorkflow:PaymentWorkflow");
    if (workflow) add({ key: "workflow", way: ["api", "temporal", "orchestrator"], at: workflow.from, took: workflow.to - workflow.from, title: "A workflow begins", text: "From here the payment gets finished, even if every server restarts." });

    const charge = span("stripe-bridge-worker", "stripe CreatePaymentIntent");
    if (charge) add({ key: "charge", way: ["temporal", "bridge", "stripe"], at: charge.from, took: charge.to - charge.from, title: "Stripe is asked to charge", text: "Here a stand-in for Stripe says yes. A real bank takes longer." });

    const called = mark("stripe");
    if (called) add({ key: "called", way: ["stripe", "bridge"], at: called.at, took: 0, title: "Stripe calls as well", text: "The same news a second way, in case an answer gets lost. Whichever comes first counts, once." });
  }

  if (booked) {
    // Stripe's call can overtake its own answer. Then that is what moved the money, by way of a workflow of its own.
    const byCall: PlaceId[] = ["bridge", "temporal", "orchestrator", "core", "database"];
    add({
      key: "booked",
      way: way === "balance" ? ["api", "core", "database"] : saved ? ["orchestrator", "core", "database"] : byCall,
      at: saved ? saved.from : booked.at,
      took: saved ? saved.to - saved.from : 0,
      title: "The money moves",
      text: entry(booked.lines ?? [], amount),
    });
  }

  if (request)
    add({
      key: "answer",
      way: ["api", "web", "you"],
      at: request.to,
      took: 0,
      title: "You have your answer",
      text: way === "balance" ? "Paid. Everything after this happens without you." : "The page says it is being paid. Nobody makes you wait for the bank.",
    });

  const done = saved?.to ?? booked?.at ?? 0;
  const news = span("webhook-dispatcher", "consume order.completed");
  if (news && booked) add({ key: "news", way: ["database", "kafka"], at: done, took: news.from - done, title: "The news gets out", text: "The database publishes what it saved by itself, so no payment goes unheard.", after: true });

  const told = span("webhook-delivery", "deliver order.completed");
  const heard = mark("told");
  if (told || heard)
    add({
      key: "told",
      way: ["kafka", "webhooks", "shop"],
      at: told?.from ?? heard!.at,
      took: told ? told.to - told.from : 0,
      title: "The shop hears",
      text: "Signed, so they know it is from us. If they had not answered, we would try again for three days.",
      after: true,
    });

  const sealed = mark("sealed");
  if (sealed) add({ key: "sealed", way: ["database", "seal"], at: sealed.at, took: 0, title: "Sealed for good", text: `Entry ${(sealed.entry ?? 0).toLocaleString("en-US")} in a record that can only grow. Change it, and everyone can tell.`, after: true });

  const receipt = span("mail-consumer", "email order.completed");
  const mailed = mark("mailed");
  if (receipt || mailed)
    add({ key: "receipt", way: ["kafka", "mail", "inbox"], at: receipt?.from ?? mailed!.at, took: receipt ? receipt.to - receipt.from : 0, title: "Your receipt is written", text: "Once, however often the news comes round.", after: true });

  return steps.sort((a, b) => Number(a.after ?? false) - Number(b.after ?? false) || a.at - b.at);
}

// What is heard of a payment that arrives, if every part says its word. The first four always come in this order.
const UNTIL_PAID: Record<Way, string[]> = {
  card: ["press", "limits", "begun", "workflow", "answer", "charge", "called", "booked"],
  balance: ["press", "limits", "booked", "answer"],
};
const AFTERWARDS = ["news", "told", "sealed", "receipt"];

/** How many of the steps, from the first, are certain to have nothing between them. What is in the database is known at once, and what
    a service saw a moment later, so the payment can have arrived before anybody has said how it set off. */
export function certain({ way, over }: TripWire, steps: Step[]): number {
  if (over) return steps.length;
  const known = new Set(steps.map(({ key }) => key));
  const before = UNTIL_PAID[way];
  const missing = before.findIndex((key) => !known.has(key));
  if (missing >= 0) return Math.min(missing, 4);
  return AFTERWARDS.every((key) => known.has(key)) ? steps.length : before.length;
}

// The entry in the books in words: what the buyer paid, what the shop has of it and what the fee was.
function entry(lines: number[], amount: number): string {
  const [paid, ...rest] = lines.toSorted((a, b) => a - b);
  const [most, least] = rest.toSorted((a, b) => b - a);
  if (lines.length !== 3 || paid >= 0 || least <= 0 || paid + most + least !== 0) return `${dollars(amount)} is written down in lines that add up to zero, or not at all.`;
  return `${dollars(paid)} from you, ${dollars(most)} to the shop, ${dollars(least)} to us. It adds up to zero or it is not saved.`;
}
