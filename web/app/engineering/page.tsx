import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { ChevronDownIcon } from "@/components/icons";
import { DemoHeader } from "@/components/demo/DemoHeader";
import { Stories } from "@/components/engineering/Stories";
import { Journey } from "@/components/map/Journey";
import { PublicFooter } from "@/components/site/PublicFooter";
import { demoEnabled } from "@/lib/demo/config";
import type { TripWire } from "@/lib/demo/trip";
import recorded from "@/lib/demo/tripRecording.json";

export const metadata: Metadata = {
  title: "Engineering marvels",
  description: "Follow one payment through every part of jwallet, then see what keeps it right, fast and open: each with what we measured.",
};

const link = "text-vault-foreground underline underline-offset-4";

// The one public page that is about how jwallet works inside: the map of its parts, then a story for each thing worth telling.
export default function EngineeringPage() {
  if (!demoEnabled) notFound();
  return (
    <div className="overflow-x-clip">
      <div className="text-vault-foreground bg-[var(--vault)]">
        <DemoHeader wide="map" />
      </div>
      <main>
      <div className="text-vault-foreground bg-[var(--vault)]" style={{ backgroundImage: "radial-gradient(52rem 36rem at 62% 21.5rem, oklch(1 0 0 / 0.07), transparent 70%)" }}>
        <Journey recorded={recorded as unknown as TripWire} />
        <div className="mx-auto max-w-[84rem] px-5 pb-16 md:pb-20">
          <details className="group border-t border-white/12 pt-5">
            <summary className="focus-visible:ring-gold/60 flex cursor-pointer list-none items-center justify-between gap-5 rounded-lg text-lg font-medium outline-none focus-visible:ring-[3px] [&::-webkit-details-marker]:hidden">
              How the map knows
              <ChevronDownIcon className="size-5 shrink-0 transition-transform group-open:rotate-180 motion-reduce:transition-none" />
            </summary>
            <div className="text-vault-muted max-w-xl space-y-4 pt-4 text-pretty">
              <p>
                Your payment carries a number from the moment you press Pay. Every service writes down when it began and finished its share, under that number, and sends it here. The standard for it is{" "}
                <a className={link} href="https://opentelemetry.io/docs/concepts/signals/traces/" rel="noreferrer">
                  OpenTelemetry
                </a>
                , so any monitoring tool could read the same.
              </p>
              <p>The database, Stripe calling back and the sealed record do not report themselves. Their times come from the rows they left behind. Waiting for the news in Kafka is the time between two reports.</p>
            </div>
          </details>
        </div>
      </div>
        <Stories />
        <p className="text-muted-foreground mx-auto max-w-6xl px-5 pt-16 pb-24 text-sm text-pretty md:pt-24 md:pb-32">
          Everyone here is invented and no real money moves. The figures are measured, most of them on one machine with 4 processors that ran everything at once, and none is an estimate. jwallet is not connected to Stripe. We learned a lot from what its engineers write.{" "}
          <Link href="/demo" className="text-foreground underline underline-offset-4">
            All demos
          </Link>
        </p>
      </main>
      <PublicFooter />
    </div>
  );
}
