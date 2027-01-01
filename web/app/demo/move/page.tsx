import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { DemoHeader } from "@/components/demo/DemoHeader";
import { Page } from "@/components/motion/Page";
import { Move, Outcome } from "@/components/move/Move";
import { demoEnabled } from "@/lib/demo/config";
import recording from "@/lib/demo/moveRecording.json";

export const metadata: Metadata = {
  title: "Move a shop while it sells",
  description: "A shop with 20,000 sales changes databases and comes back, while its customers keep paying.",
  robots: { index: false },
};

const recorded = new Date(`${recording.recorded}T00:00:00Z`).toLocaleDateString("en-GB", { day: "numeric", month: "long", year: "numeric", timeZone: "UTC" });

// For people who build things, like the engine page. The demo has one database, so this plays back a run made elsewhere.
export default function MovePage() {
  if (!demoEnabled) notFound();
  return (
    <Page>
      <div className="min-h-dvh overflow-x-clip">
        <DemoHeader wide />
        <main className="mx-auto max-w-7xl px-5 pt-4 pb-20 md:pt-10 md:pb-28">
          <h1 className="font-display rise-in max-w-5xl text-[2.9rem] leading-[0.9] text-balance md:text-[5rem]">
            Move the whole shop. Keep selling.
          </h1>
          <p className="text-muted-foreground rise-in mt-5 max-w-2xl text-lg text-pretty" style={{ "--i": 1 } as React.CSSProperties}>
            A shop with 20,000 sales changes databases and comes back, with customers paying all the way through. Each dot is one tap on Pay in a real run, recorded on a test machine on {recorded}. Some people tap twice, and still pay once.
          </p>
          <div className="rise-in mt-10" style={{ "--i": 2 } as React.CSSProperties}>
            <Move />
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
                Why nothing gets lost
              </h2>
              <p className="text-muted-foreground mt-4 max-w-lg text-lg text-pretty">
                One row says which database may take the shop’s money, and every payment reads it as it is written down. At most one of them ever says yes.
              </p>
            </div>
            <div className="text-muted-foreground space-y-4 text-pretty">
              <p>
                If the program that moves the shop dies with the door shut, the payments that are waiting open it again by themselves. We killed it at every step, in both directions: 3,704 payments, none lost or doubled, and the shop was open again within 1.8 seconds.
              </p>
              <p>
                The plan is Stripe’s. Jimmy Morzaria and Suraj Narkhede wrote it down in{" "}
                <a
                  className="text-foreground underline underline-offset-4"
                  href="https://stripe.dev/blog/how-stripes-document-databases-supported-99.999-uptime-with-zero-downtime-data-migrations"
                  rel="noreferrer"
                >
                  How Stripe’s document databases supported 99.999% uptime with zero-downtime data migrations
                </a>
                . Theirs moves petabytes. Ours moves one shop, between two databases on one machine, and so far only a shop whose customers pay from their jwallet balance.
              </p>
              <p>
                <Link href="/demo/engine" className="text-foreground underline underline-offset-4">
                  Fire some payments yourself
                </Link>
                , or read about{" "}
                <Link href="/engineering" className="text-foreground underline underline-offset-4">
                  the rest of the engineering
                </Link>
                .
              </p>
            </div>
          </section>
        </main>
        <footer className="border-t">
          <p className="text-muted-foreground mx-auto max-w-7xl px-5 py-8 text-sm">Everyone here is invented and no real money moves. The run and its figures are real. jwallet is not connected to Stripe.</p>
        </footer>
      </div>
    </Page>
  );
}
