import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { Cells, Outcome } from "@/components/cells/Cells";
import { DemoHeader } from "@/components/demo/DemoHeader";
import recording from "@/lib/demo/cellsBreak.json";
import { demoEnabled } from "@/lib/demo/config";
import { Page } from "@/components/motion/Page";

export const metadata: Metadata = {
  title: "Break a third of jwallet",
  description: "Three separate copies of the system, each with its own shops. One breaks and the others do not notice, one gets too busy and its shops move out by themselves.",
  robots: { index: false },
};

const recorded = new Date(`${recording.recorded}T00:00:00Z`).toLocaleDateString("en-GB", { day: "numeric", month: "long", year: "numeric", timeZone: "UTC" });

const CREDITS = [
  {
    href: "https://docs.aws.amazon.com/wellarchitected/latest/reducing-scope-of-impact-with-cell-based-architecture/reducing-scope-of-impact-with-cell-based-architecture.html",
    title: "Reducing the scope of impact with cell-based architecture",
    by: "Amazon Web Services. Cells that share nothing, with as little as possible in front of them.",
  },
  {
    href: "https://slack.engineering/slacks-migration-to-a-cellular-architecture/",
    title: "Slack’s migration to a cellular architecture",
    by: "Cooper Bethea, Slack. Why something half broken is worse than something gone.",
  },
  {
    href: "https://www.usenix.org/conference/osdi16/technical-sessions/presentation/adya",
    title: "Slicer: auto-sharding for datacenter applications",
    by: "Atul Adya and others, Google. How to choose what to move: the most relief for the least copying.",
  },
  {
    href: "https://stripe.dev/blog/how-stripes-document-databases-supported-99.999-uptime-with-zero-downtime-data-migrations",
    title: "How Stripe’s document databases supported 99.999% uptime with zero-downtime data migrations",
    by: "Jimmy Morzaria and Suraj Narkhede, Stripe. How a shop moves while it sells.",
  },
];

// For people who build things, like the page about a moving shop. The demo is one cell, so this plays back runs made elsewhere.
export default function CellsPage() {
  if (!demoEnabled) notFound();
  return (
    <Page>
      <div className="min-h-dvh overflow-x-clip">
        <DemoHeader wide />
        <main className="mx-auto max-w-7xl px-5 pt-4 pb-20 md:pt-10 md:pb-28">
          <h1 className="font-display rise-in max-w-5xl text-[2.9rem] leading-[0.9] text-balance md:text-[5rem]">
            Break a third of it. The rest sells on.
          </h1>
          <p className="text-muted-foreground rise-in mt-5 max-w-2xl text-lg text-pretty" style={{ "--i": 1 } as React.CSSProperties}>
            Here jwallet runs as three separate copies, called cells, each with its own shops, customers and database. These are two real runs, recorded on a test machine on {recorded}. Each large circle is a shop and each dot somebody paying.
          </p>
          <div className="rise-in mt-10" style={{ "--i": 2 } as React.CSSProperties}>
            <Cells />
          </div>

          <section aria-labelledby="outcome" className="mt-20 md:mt-28">
            <h2 id="outcome" className="font-display text-[2.3rem] leading-[0.94] text-balance md:text-[3rem]">
              What the customers noticed
            </h2>
            <div className="mt-8">
              <Outcome />
            </div>
          </section>

          <section aria-labelledby="how" className="mt-20 grid gap-x-16 gap-y-8 md:mt-28 lg:grid-cols-2">
            <div>
              <h2 id="how" className="font-display text-[2.3rem] leading-[0.94] text-balance md:text-[3rem]">
                Nothing in the middle to break
              </h2>
              <p className="text-muted-foreground mt-4 max-w-lg text-lg text-pretty">
                Every number we give out says which cell it was made in, so whoever calls knows where to go. There is no switchboard that could take all cells down with it, and no head office that decides which shop moves.
              </p>
              <p className="text-muted-foreground mt-4 max-w-lg text-pretty">
                It has a price. If your wallet is in the broken cell, you cannot pay from it anywhere until the cell is back. And so far only shops whose customers pay from their jwallet balance can move. The live demo is a single cell.
              </p>
              <p className="mt-6 flex flex-wrap gap-x-6 gap-y-2">
                <Link href="/demo/move" className="underline underline-offset-4">
                  Watch one shop move, up close
                </Link>
                <Link href="/engineering" className="underline underline-offset-4">
                  More engineering
                </Link>
              </p>
            </div>
            <div>
              <h3 className="text-muted-foreground">The ideas come from</h3>
              <ul className="mt-4 space-y-5">
                {CREDITS.map(({ href, title, by }) => (
                  <li key={href}>
                    <a href={href} rel="noreferrer" className="underline underline-offset-4">
                      {title}
                    </a>
                    <p className="text-muted-foreground mt-1 text-sm text-pretty">{by}</p>
                  </li>
                ))}
              </ul>
            </div>
          </section>
        </main>
        <footer className="border-t">
          <p className="text-muted-foreground mx-auto max-w-7xl px-5 py-8 text-sm">Everyone here is invented and no real money moves. The runs and their figures are real. jwallet is not connected to any of the companies named here.</p>
        </footer>
      </div>
    </Page>
  );
}
