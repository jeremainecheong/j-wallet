import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { DemoHeader } from "@/components/demo/DemoHeader";
import { Journey } from "@/components/map/Journey";
import { demoEnabled } from "@/lib/demo/config";
import type { TripWire } from "@/lib/demo/trip";
import recorded from "@/lib/demo/tripRecording.json";

export const metadata: Metadata = {
  title: "One payment, every part",
  description: "Pay, and watch your payment go through every part of a real payment system, by the millisecond.",
  robots: { index: false },
};

const link = "text-vault-foreground underline underline-offset-4";

// For people who build things, like the engine page: what jwallet is made of, lit up by one payment.
export default function MapPage() {
  if (!demoEnabled) notFound();
  return (
    <div
      className="text-vault-foreground min-h-dvh overflow-x-clip bg-[var(--vault)]"
      style={{ backgroundImage: "radial-gradient(52rem 36rem at 62% 26rem, oklch(1 0 0 / 0.07), transparent 70%)" }}
    >
      <DemoHeader wide="map" />
      <main>
        <Journey recorded={recorded as unknown as TripWire} />
        <section aria-labelledby="how" className="mx-auto grid max-w-[84rem] gap-x-16 gap-y-6 px-5 pb-24 md:pb-32 lg:grid-cols-2">
          <h2 id="how" className="font-display text-[2rem] leading-[1.08] text-balance md:text-[2.75rem]">
            How this page knows
          </h2>
          <div className="text-vault-muted max-w-xl space-y-4 text-pretty">
            <p>
              Your payment carries a number from the moment you press Pay. Every service writes down when it began and finished its share, under that number, and sends it here. The standard for it is{" "}
              <a className={link} href="https://opentelemetry.io/docs/concepts/signals/traces/" rel="noreferrer">
                OpenTelemetry
              </a>
              , so any monitoring tool could read the same.
            </p>
            <p>The database, Stripe calling back and the sealed record do not report themselves. Their times come from the rows they left behind. Waiting for the news in Kafka is the time between two reports.</p>
            <p>
              One payment is slow motion. To see many at once,{" "}
              <Link className={link} href="/demo/engine">
                fire 500 of them
              </Link>
              .
            </p>
          </div>
        </section>
      </main>
      <footer className="border-t border-white/12">
        <p className="text-vault-muted mx-auto max-w-[84rem] px-5 py-8 text-sm">Everyone here is invented and no real money moves. The payment, the services and the times are real. jwallet is not connected to Stripe.</p>
      </footer>
    </div>
  );
}
