import type { Metadata } from "next";
import Link from "next/link";
import { cache, Suspense } from "react";
import { ArrowRight } from "@/components/icons";
import { DataError, Loading, OpsHead, Waiting } from "@/components/ops/parts";
import { ui as styles } from "@/components/ops/ui";
import { StatusBadge } from "@/components/StatusBadge";
import { opsRest } from "@/lib/ops/client";
import { featurePath, toneOf, whoHasIt, type Feature } from "@/lib/ops/features";

export const metadata: Metadata = { title: "Features" };

export default function FeaturesPage() {
  return (
    <>
      <OpsHead title="Features" waiting={<HowMany />}>
        Give a feature to one shop first, then to more, and take it away within a second when something is wrong. What customers already bought keeps working. A
        feature that keeps failing turns itself off.
      </OpsHead>
      <Suspense fallback={<Loading />}>
        <Features />
      </Suspense>
    </>
  );
}

// Asked once, for the number beside the title and for the list under it.
const load = cache(() => opsRest<{ features: Feature[] }>("/ops/features"));

async function HowMany() {
  const found = await load().catch(() => null);
  const off = found?.features.filter((feature) => feature.stopped).length;
  // The list below says what went wrong, and where nothing is off there is nothing to say.
  return off ? <Waiting bad note="For every shop, until somebody turns it on again.">{off} off</Waiting> : null;
}

async function Features() {
  let features: Feature[];
  try {
    features = (await load()).features;
  } catch (error) {
    return <DataError error={error} />;
  }
  return (
    <>
      <List title="What shops use" features={features.filter((feature) => !feature.inside)} />
      <List title="How jwallet works inside" features={features.filter((feature) => feature.inside)} />
    </>
  );
}

function List({ title, features }: { title: string; features: Feature[] }) {
  // What is off comes first: somebody may be waiting for it.
  const rows = features.toSorted((a, b) => Number(b.stopped) - Number(a.stopped));
  return (
    <section className="space-y-4">
      <h2 className={styles.sectionTitle}>{title}</h2>
      <ul className="divide-y border-y text-sm">
        {rows.map((feature) => (
          <li key={feature.key} className="hover:bg-accent/40 group relative flex flex-wrap items-center gap-x-6 gap-y-2 px-0.5 py-2.5 transition-colors">
            <div className="min-w-0 flex-1 basis-64 xl:grid xl:grid-cols-[15rem_minmax(0,1fr)] xl:items-baseline xl:gap-x-6">
              <Link
                href={featurePath(feature.key)}
                className="focus-visible:after:ring-ring/60 font-medium outline-none after:absolute after:inset-0 focus-visible:after:ring-[3px] focus-visible:after:ring-inset"
              >
                {feature.name}
              </Link>
              <p className="text-muted-foreground text-pretty">{feature.about}</p>
            </div>
            <StatusBadge status={toneOf(feature)} label={whoHasIt(feature)} />
            <ArrowRight className="text-muted-foreground size-4 transition-transform group-hover:translate-x-0.5 max-sm:hidden motion-reduce:transition-none" aria-hidden />
          </li>
        ))}
      </ul>
    </section>
  );
}
