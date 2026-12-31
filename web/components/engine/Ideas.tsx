import Link from "next/link";
import { ChevronDownIcon } from "@/components/icons";
import type { Burst } from "@/lib/demo/burst";

const count = (n: number) => n.toLocaleString("en-US");
const times = (n: number, one: string, many = `${one}s`) => `${count(n)} ${n === 1 ? one : many}`;

type Credit = { title: string; by: string; href: string };
type Idea = {
  title: string;
  text: string[];
  credits?: Credit[];
  /** Where to try it. */
  link?: { text: string; href: string };
  /** What the burst on screen shows of it. */
  seen: (burst: Burst) => { figure: string; says: string } | null;
  line?: boolean;
};

const IDEAS: Idea[] = [
  {
    title: "Ask as often as you like, pay once",
    text: [
      "A phone loses its signal just after Pay. Did it go through? It cannot know, so it asks again, with the same key as before. The key and the payment are saved in one step, so there is never a payment without its key: the second request finds the first one’s answer and gets that.",
      "A no is kept as firmly as a yes. Our own tests found out why: a late copy of a declined payment could still go through after its sender had been told it failed, and had perhaps paid again.",
    ],
    credits: [
      { title: "Designing robust and predictable APIs with idempotency", by: "Brandur Leach, Stripe", href: "https://stripe.com/blog/idempotency" },
      { title: "Because nobody likes being charged twice", by: "Ben Smith, Stripe", href: "https://stripe.dev/blog/because-nobody-likes-being-charged-twice" },
    ],
    seen: ({ figures, trouble }) =>
      figures.repeats > 0
        ? { figure: count(figures.repeats), says: `extra copies sent, and ${figures.mixed_up === 0 ? "nobody was charged twice" : `${times(figures.mixed_up, "payment")} got two different answers`}.` }
        : { figure: "0", says: trouble === "lost" ? "answers lost so far." : "answers lost in this burst. Fire one where answers get lost to see it work." },
  },
  {
    title: "Write it down, never rub it out",
    text: [
      "A payment is two lines in a journal: so much from here, the same amount to there. Lines are only ever added. The database refuses to change or delete them, even for our own code, and a mistake is put right by writing its opposite.",
      "So a balance is never something we have to believe. Add up the lines and it has to come out. That is what the paper above does after every burst, and what a job does for the whole ledger.",
    ],
    credits: [{ title: "Ledger: Stripe’s system for tracking and validating money movement", by: "Ilya Ganelin, Stripe", href: "https://stripe.dev/blog/ledger-stripe-system-for-tracking-and-validating-money-movement" }],
    seen: ({ proof, samples }) => {
      const lines = proof?.find((check) => check.name === "recount")?.looked_at;
      return lines ? { figure: count(lines), says: `lines added up again just now, and the total seen the same ${times(samples.length, "time")} along the way.` } : null;
    },
  },
  {
    title: "And let anybody catch us at it",
    text: [
      "“We never change the past” is easy to say about your own database. So every journal is also sealed into a second log, as the next leaf of a tree of hashes whose top is signed. Your phone keeps the last top it saw, and next time asks for proof that the log still begins with it.",
      "Change one cent of an old payment, with every right on the database, and that proof cannot be made any more. Stripe’s post on their Ledger gave us the log that is never edited. The proof is our addition, borrowed from how browsers keep watch on website certificates.",
    ],
    credits: [
      { title: "Ledger: Stripe’s system for tracking and validating money movement", by: "Ilya Ganelin, Stripe", href: "https://stripe.dev/blog/ledger-stripe-system-for-tracking-and-validating-money-movement" },
      { title: "RFC 9162, Certificate Transparency", by: "Ben Laurie, Eran Messeri and Rob Stradling", href: "https://www.rfc-editor.org/rfc/rfc9162.html" },
    ],
    link: { text: "Try to cheat, and check a payment", href: "/books" },
    seen: () => null,
  },
  {
    title: "Try everything that could happen",
    text: [
      "Tests check what somebody thought of. So we also wrote down the rules for moving money as a small model, and had a program try every order in which messages can get lost, arrive twice or come too late. Then we broke the real thing at random, servers, network and clocks, and compared what every customer was told with the books.",
      "It paid off. If Stripe’s answer to a payout got lost and our Stripe key stopped working just then, a shop could have had its money twice. Nobody would have written a test for that.",
    ],
    credits: [
      { title: "TLA+", by: "Leslie Lamport", href: "https://lamport.azurewebsites.net/tla/tla.html" },
      { title: "Jepsen", by: "Kyle Kingsbury", href: "https://jepsen.io" },
    ],
    seen: () => ({ figure: "0 of 5,525", says: "confirmed payments lost or doubled while 65 things broke. Not from this server: see below for what it ran on." }),
  },
  {
    title: "A made-up world for every bad day",
    text: [
      "We also built a small ledger of our own, to see how far that goes. It lives in invented worlds, each made from one number: the power fails in the middle of a sentence, the disk forgets a page, messages arrive twice or not at all. The same number always gives the same day, so a mistake can be watched again from the start.",
      "One world in 22,000 caught us out. A second copy of the books was told about a payment a few thousandths of a second too early. No ordinary test would have waited for that day.",
    ],
    credits: [
      { title: "Simulation and Testing", by: "FoundationDB", href: "https://apple.github.io/foundationdb/testing.html" },
      { title: "TigerBeetle", by: "TigerBeetle", href: "https://docs.tigerbeetle.com/" },
    ],
    seen: () => ({ figure: "14 of 14", says: "mistakes we put into it on purpose were noticed. It runs beside the real books, and no payment here depends on it." }),
  },
  {
    title: "Stand in line, in the same order",
    text: [
      "Two payments that touch the same two wallets could each hold one and wait for the other for ever. Ours always lock the wallet with the lower number first, so that cannot happen: they queue instead.",
      "The database checks the rest. It behaves as if payments ran one after another, and when two really did get in each other’s way, one of them quietly starts over. Accounts every payment touches, such as our own fees, are split into sixteen parts, so there are sixteen queues instead of one.",
    ],
    seen: ({ figures, trouble }) => ({
      figure: count(figures.run_again),
      says: `${figures.run_again === 1 ? "payment" : "payments"} started over in this burst.${trouble === "rush" ? " Everybody wanted the same wallet." : " Have everybody pay one person and watch it climb."}`,
    }),
  },
  {
    title: "Share the trip",
    text: [
      "When a shop is busy, payments arrive while others are still being written down. They used to go to the books one by one. Now whoever gets there first takes everybody who is waiting, writes it all in one go and hands out the answers. Each payment still has its own lines, and one that is refused does not hold up the rest.",
      "Nobody waits for a group to fill up. On a quiet day a payment simply goes alone.",
    ],
    credits: [
      {
        title: "Flat combining and the synchronization-parallelism tradeoff",
        by: "Danny Hendler, Itai Incze, Nir Shavit and Moran Tzafrir",
        href: "https://people.csail.mit.edu/shanir/publications/Flat%20Combining%20SPAA%2010.pdf",
      },
    ],
    seen: () => ({ figure: "7 times", says: "as many payments from the same machine. Not from this server: see below for what it ran on." }),
  },
  {
    title: "Slow down before anyone notices",
    text: [
      "This page shares a small server with everybody else looking at the demo. So ten times a second the burst opens a wallet that has nothing to do with it and times that. Still quick? One more payment may run at once. Slower? Half of them must wait. It is the rule that keeps the internet from choking, with other people’s waiting as the signal.",
      "The button has limits too: one burst at a time, a few for each visitor, and a slow trickle for everybody. In jwallet itself the same idea decides who goes first when it is too busy: browsing waits, paying does not.",
    ],
    credits: [{ title: "Scaling your API with rate limiters", by: "Paul Tarjan, Stripe", href: "https://stripe.com/blog/rate-limiters" }],
    seen: ({ figures, samples, usual }) => {
      const slowest = Math.max(0, ...samples.map(({ others }) => others));
      if (samples.length === 0) return null;
      return figures.slowed > 0
        ? { figure: times(figures.slowed, "time"), says: `the burst halved itself, because somebody else’s wallet took up to ${slowest} ms to open instead of ${usual}.` }
        : { figure: `${slowest} ms`, says: `is the longest somebody else waited for their wallet, against ${usual} ms before the burst. It never had to slow down.` };
    },
  },
  {
    title: "One line that tells the whole story",
    text: ["When a burst ends it writes a single line with everything worth knowing about it. No digging through thousands of log lines to find out what happened: search for one, add up many. This is the line the burst above left behind."],
    credits: [{ title: "Fast and flexible observability with canonical log lines", by: "Brandur Leach, Stripe", href: "https://stripe.com/blog/canonical-log-lines" }],
    seen: () => null,
    line: true,
  },
  {
    title: "Change it while it runs",
    text: [
      "A new version goes live one service at a time, and every change to the database has to suit the version before it as well, so there is always a way back. A check refuses the ones that do not.",
      "A shop can also move to a different database while its customers pay. We learned how from Stripe, and built our own small version: payments that arrive during the switch wait for a moment instead of failing.",
    ],
    credits: [
      {
        title: "How Stripe’s document databases supported 99.999% uptime with zero-downtime data migrations",
        by: "Jimmy Morzaria and Suraj Narkhede, Stripe",
        href: "https://stripe.dev/blog/how-stripes-document-databases-supported-99.999-uptime-with-zero-downtime-data-migrations",
      },
    ],
    link: { text: "Watch a shop move", href: "/demo/move" },
    seen: () => ({ figure: "0 of 3,938", says: "requests failed while a busy shop changed databases 8 times. Not from this server: see below for what it ran on." }),
  },
];

export function Ideas({ burst }: { burst: Burst | null }) {
  return (
    <ul className="divide-y divide-white/12 border-y border-white/12">
      {IDEAS.map(({ title, text, credits, link, seen, line }) => {
        const shown = burst && seen(burst);
        return (
          <li key={title}>
            <details className="group">
              <summary className="focus-visible:ring-gold/60 flex cursor-pointer list-none items-center justify-between gap-5 rounded-lg py-5 outline-none focus-visible:ring-[3px] [&::-webkit-details-marker]:hidden">
                <h3 className="text-lg leading-snug font-medium text-balance md:text-xl">{title}</h3>
                <ChevronDownIcon className="size-5 shrink-0 transition-transform group-open:rotate-180 motion-reduce:transition-none" />
              </summary>
              <div className="grid gap-x-16 gap-y-6 pt-1 pb-10 md:grid-cols-[1.35fr_1fr]">
                <div className="max-w-xl space-y-4">
                  {text.map((paragraph) => (
                    <p key={paragraph.slice(0, 24)} className="text-vault-muted leading-relaxed text-pretty">
                      {paragraph}
                    </p>
                  ))}
                </div>
            <div className="flex min-w-0 flex-col gap-6">
              {shown && (
                <div>
                  <p className="font-display tabular text-[2.6rem] leading-none">{shown.figure}</p>
                  <p className="text-vault-muted mt-2 max-w-xs text-pretty">{shown.says}</p>
                </div>
              )}
              {line && burst?.line && (
                <p tabIndex={0} role="group" aria-label="The burst’s log line" className="max-h-52 overflow-y-auto rounded-2xl bg-black/40 p-4 font-mono text-xs leading-relaxed break-words ring-1 ring-white/10 outline-none focus-visible:ring-2 focus-visible:ring-white/50">
                  {burst.line}
                </p>
              )}
              {link && (
                <Link href={link.href} className="w-fit font-medium underline underline-offset-4">
                  {link.text}
                </Link>
              )}
              {credits && (
                <div className="md:mt-auto">
                  <p className="text-vault-muted text-sm">The idea comes from</p>
                  <ul className="mt-1.5 space-y-2">
                    {credits.map(({ title: post, by, href }) => (
                      <li key={href}>
                        <a href={href} target="_blank" rel="noreferrer" className="group focus-visible:ring-gold/60 block w-fit rounded outline-none focus-visible:ring-[3px]">
                          <span className="font-medium text-pretty underline decoration-white/30 underline-offset-4 group-hover:decoration-white">
                            {post}
                          </span>
                          <span className="text-vault-muted block text-sm">{by}</span>
                        </a>
                      </li>
                    ))}
                  </ul>
                </div>
              )}
            </div>
              </div>
            </details>
          </li>
        );
      })}
    </ul>
  );
}
