// The stories on /engineering: what the trouble is, what we did about it, and what came out. A story goes here once it has a
// measured result (lib/demo/measured.ts), and its picture (pictures.tsx) shows numbers or steps that are true, never a mood.
import type { ComponentType } from "react";
import { Answers, Busy, Dots, Ledgers, Load, Lost, Moving, Planted, Regions, Speeds, Tampering, Thieves, Years } from "./pictures";

type Credit = { title: string; by: string; href: string };
export type Story = {
  id: string;
  title: string;
  trouble: string;
  did: string[];
  picture: ComponentType;
  /** Rows of MEASURED, the most telling first. */
  results: string[];
  try?: { text: string; href: string };
  credits?: Credit[];
};

const LEDGER = { title: "Ledger: Stripe’s system for tracking and validating money movement", by: "Ilya Ganelin, Stripe", href: "https://stripe.dev/blog/ledger-stripe-system-for-tracking-and-validating-money-movement" };

export const CHAPTERS: { title: string; stories: Story[] }[] = [
  {
    title: "Right to the cent",
    stories: [
      {
        id: "pay-once",
        title: "Ask twice, pay once",
        trouble: "A phone loses its signal just after Pay. Did it go through? It cannot know, so it asks again. Ask carelessly and somebody pays twice.",
        did: [
          "Every request carries a key, and a repeat carries the same one. The key and the payment are saved in one step, so there is never one without the other. The second request finds the first one’s answer and gets that.",
          "A no is kept as firmly as a yes. Our own tests found out why: a late copy of a declined payment could still go through after its sender had been told it failed.",
        ],
        picture: Answers,
        results: ["fuzz"],
        try: { text: "Lose one answer in four", href: "/demo/engine" },
        credits: [
          { title: "Designing robust and predictable APIs with idempotency", by: "Brandur Leach, Stripe", href: "https://stripe.com/blog/idempotency" },
          { title: "Because nobody likes being charged twice", by: "Ben Smith, Stripe", href: "https://stripe.dev/blog/because-nobody-likes-being-charged-twice" },
        ],
      },
      {
        id: "broken-on-purpose",
        title: "Break it before the world does",
        trouble: "Tests check what somebody thought of. Money goes missing in the cases nobody did: an answer lost here, a server gone there, in just the wrong order.",
        did: [
          "So the rules for moving money are also written as a small model, and a program tries every order of events in it. Then we attack the real thing at random, its servers, network and clocks, while a judge compares what every customer was told with the books.",
          "The model found a payout that a shop could have had twice. It needed a lost answer from Stripe and a dead key in the same moment, and nobody would have written a test for that.",
        ],
        picture: Dots,
        results: ["torture", "prove"],
        credits: [
          { title: "TLA+", by: "Leslie Lamport", href: "https://lamport.azurewebsites.net/tla/tla.html" },
          { title: "Jepsen", by: "Kyle Kingsbury", href: "https://jepsen.io" },
        ],
      },
      {
        id: "asked-first",
        title: "Ask the new version first",
        trouble: "Every test can pass and a new version still be wrong: a fee rounded the other way, a receipt that is never sent. Usually the first to know is a customer.",
        did: [
          "So before a new version may touch money, it is asked everything customers are asking the running one at that moment. Both work on a private copy of the books. We compare every answer, then every table and every balance. One difference, and the release stops.",
          "Asking twice is easy for a page and hard for a payment: it would pay twice, and every new order gets a random number. So each version pays on its own copy, and we keep track of which number here is which number there.",
        ],
        picture: Planted,
        results: ["shadow"],
        credits: [
          { title: "Diffy: Testing services without writing tests", by: "Twitter", href: "https://blog.x.com/engineering/en_us/a/2015/diffy-testing-services-without-writing-tests" },
          { title: "Scientist", by: "GitHub", href: "https://github.com/github/scientist" },
          { title: "Online migrations at scale", by: "Jacqueline Xu, Stripe", href: "https://stripe.com/blog/online-migrations" },
        ],
      },
      {
        id: "sealed",
        title: "Books that even we cannot rewrite",
        trouble: "“We never change the past” is easy to say about your own database. Somebody with full access could, and ordinary bookkeeping would not notice.",
        did: [
          "Lines are only ever added, and each entry is sealed into a second log: a tree of hashes whose top is signed. Your phone keeps the last top it saw, and next time asks for proof that the log still begins with it.",
          "Then we attacked it with every right on the database. Even with the signing key stolen and the whole log rewritten, the customer’s own device knew.",
        ],
        picture: Tampering,
        results: ["tamper"],
        try: { text: "Try to cheat by a cent", href: "/books" },
        credits: [LEDGER, { title: "RFC 9162, Certificate Transparency", by: "Ben Laurie, Eran Messeri and Rob Stradling", href: "https://www.rfc-editor.org/rfc/rfc9162.html" }],
      },
      {
        id: "thief",
        title: "The thief every check lets through",
        trouble: "We check each payment before money moves. A careful thief knows that, and spreads out: one stolen card at each of thirty shops, or money that hops through four accounts. Every single check is right to say it looks harmless.",
        did: [
          "So Flink reads all of those checks as one stream and remembers them across people, shops and networks. It looks for four patterns, and tells core what it found. The next payment that belongs to one is stopped, or waits for a person.",
          "No payment waits for Flink, and without it everything goes on as before. It is not free: with the machine full, sending money takes 97 ms instead of 85. And the first steps of a pattern always go through.",
        ],
        picture: Thieves,
        results: ["thief"],
        try: { text: "Steal $240 and pass it on", href: "/demo/thief" },
        credits: [
          { title: "The ML flywheel: How we continually improve our models to reduce card testing", by: "Ryan Drapeau and Inayat Khosla, Stripe", href: "https://stripe.com/gb/blog/the-ml-flywheel-how-we-continually-improve-our-models-to-reduce-card-testing" },
        ],
      },
    ],
  },
  {
    title: "Fast when it is full",
    stories: [
      {
        id: "together",
        title: "Payments that share the trip",
        trouble: "Each payment made its own trip to the books and waited for the disk alone. At a busy moment most of the time went into queueing.",
        did: [
          "Now whoever gets there first takes everybody who is waiting, writes it all in one go and hands out the answers. One that is refused does not hold up the rest, and on a quiet day a payment simply goes alone.",
          "Two payments that want the same two wallets always lock them in the same order, so they can never wait for each other for ever.",
        ],
        picture: Speeds,
        results: ["together"],
        try: { text: "Fire 500 payments at once", href: "/demo/engine" },
        credits: [{ title: "Flat combining and the synchronization-parallelism tradeoff", by: "Danny Hendler, Itai Incze, Nir Shavit and Moran Tzafrir", href: "https://people.csail.mit.edu/shanir/publications/Flat%20Combining%20SPAA%2010.pdf" }],
      },
      {
        id: "ledger",
        title: "A ledger that can do nothing else",
        trouble: "Much of the work in a payment is the database’s: it locks rows, plans queries and keeps indexes. It can do anything, and a ledger needs hardly any of it. So how quick is a program that only knows how to keep books?",
        did: [
          "We built one, in Python. The balances live in memory and one thread owns them, so there is nothing to wait for. Everything is written to a log on disk first, and whoever arrives meanwhile shares the next write. Then we tried to break it in made-up worlds, where the power goes in the middle of a write and a judge compares every answer.",
          "No customer’s money depends on it. It can follow the real books and compare every balance with them. It says yes only once a second machine has the payment on its disk too, so nothing it confirmed is lost when one of the two breaks. A whole payment also has an order and a fraud check, so jwallet would not become 10 times faster with it.",
        ],
        picture: Ledgers,
        results: ["ledger"],
        try: { text: "Race it against the database", href: "/demo/race" },
        credits: [
          { title: "TigerBeetle", by: "the TigerBeetle team", href: "https://docs.tigerbeetle.com/about/architecture" },
          { title: "Simulation and Testing", by: "the FoundationDB team", href: "https://apple.github.io/foundationdb/testing.html" },
        ],
      },
      {
        id: "years",
        title: "Two years of business, and still quick",
        trouble: "Everything is fast in an empty database. The slow query shows up in the second year, at the biggest shop, on a Saturday.",
        did: [
          "So we made up two years: 44 million payments with seasons, regulars, refunds and disputes. Then we timed every page again and fixed what had slowed down. A check now refuses any query that would read a whole table.",
          "Seven of 33 pages still miss their target. All of them belong to the one shop with 2.2 million sales, or to one very busy customer. Everything that takes or sends money is inside.",
        ],
        picture: Years,
        results: ["years"],
      },
      {
        id: "busy",
        title: "When it is too busy, paying goes first",
        trouble: "Send a server twice what it can do and everybody waits, then everybody gives up. The person at the till is stuck behind people who are only looking.",
        did: ["Each kind of request has its place in line. When the machine is full, browsing is told to come back in a moment, then opening a checkout, and paying last of all. The app waits and asks again by itself."],
        picture: Busy,
        results: ["busy"],
        credits: [{ title: "Scaling your API with rate limiters", by: "Paul Tarjan, Stripe", href: "https://stripe.com/blog/rate-limiters" }],
      },
    ],
  },
  {
    title: "Open while things break",
    stories: [
      {
        id: "lost",
        title: "Lose a server, keep the money",
        trouble: "Machines die without saying goodbye, often in the middle of a payment.",
        did: [
          "Nothing is confirmed before the database has it safely, and whatever was under way is asked for again with the same key. With several copies of everything, another one takes over.",
          "The longest wait is the database making sure that one of its servers is really gone. We tried to make it hurry. It risked handing over when nothing was wrong, so we let it take its seconds.",
        ],
        picture: Lost,
        results: ["killed", "restore"],
      },
      {
        id: "region",
        title: "Lose a whole region",
        trouble: "Three servers in one building survive a broken server. They do not survive the building: a flood, a cut cable, one wrong command.",
        did: [
          "So the books can be kept in three regions at once, and nobody hears yes until two of them have it. When the region that leads is gone, the next one takes over by itself, and whoever got no answer asks there, with the same key.",
          "It is not free. Every payment waits for one trip to the next region, about 9 thousandths of a second, and a busy ledger does a sixth less. Lose two regions and everything stops, because one alone cannot know whether it is the last. Our regions were simulated, and the live demo is still a single server.",
        ],
        picture: Regions,
        results: ["region"],
        try: { text: "Pick a region to lose", href: "/demo/region" },
        credits: [{ title: "Multi-region capabilities", by: "Cockroach Labs", href: "https://www.cockroachlabs.com/docs/stable/multiregion-overview" }],
      },
      {
        id: "moving",
        title: "Change the database under an open shop",
        trouble: "A shop outgrows its database. The usual way is to close for a night and move.",
        did: [
          "The shop is copied while it sells, and the copy keeps up with every new sale. For the switch, payments wait at the door for about a third of a second, and then go on in the new place. Nobody sees an error.",
          "New versions go live the same way, one service at a time, with a way back.",
        ],
        picture: Moving,
        results: ["move", "release"],
        try: { text: "Watch a shop move", href: "/demo/move" },
        credits: [
          {
            title: "How Stripe’s document databases supported 99.999% uptime with zero-downtime data migrations",
            by: "Jimmy Morzaria and Suraj Narkhede, Stripe",
            href: "https://stripe.dev/blog/how-stripes-document-databases-supported-99.999-uptime-with-zero-downtime-data-migrations",
          },
        ],
      },
      {
        id: "cells",
        title: "Break a third, and the rest sells on",
        trouble: "One database for everybody means one bad day for everybody. And when one shop is very busy, all the others wait with it.",
        did: [
          "So jwallet can run as several complete copies, called cells, each with its own shops, wallets and database. They share nothing, and there is no switchboard in the middle that could take them all down. When a cell stops answering, the others stop waiting for it after five tries.",
          "A cell that is too busy looks for shops that would help most by leaving, asks the others for room and moves them while they sell. When it is quiet again they go home. The live demo is a single cell.",
        ],
        picture: Load,
        results: ["cells", "balance"],
        try: { text: "Watch a cell break", href: "/demo/cells" },
        credits: [
          { title: "Reducing the scope of impact with cell-based architecture", by: "Amazon Web Services", href: "https://docs.aws.amazon.com/wellarchitected/latest/reducing-scope-of-impact-with-cell-based-architecture/reducing-scope-of-impact-with-cell-based-architecture.html" },
          { title: "Slack’s migration to a cellular architecture", by: "Cooper Bethea, Slack", href: "https://slack.engineering/slacks-migration-to-a-cellular-architecture/" },
          { title: "Slicer: auto-sharding for datacenter applications", by: "Atul Adya and others, Google", href: "https://www.usenix.org/conference/osdi16/technical-sessions/presentation/adya" },
        ],
      },
    ],
  },
];
