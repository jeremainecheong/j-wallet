import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { Suspense } from "react";
import { ChevronLeft } from "@/components/icons";
import { ChooseShop, ShareOfShops, ShopSwitch, StartFeature, StopFeature } from "@/components/ops/FeatureControls";
import { DataError, Empty, Loading } from "@/components/ops/parts";
import { ui as styles } from "@/components/ops/ui";
import { StatusBadge } from "@/components/StatusBadge";
import { OpsRefusal, opsRest } from "@/lib/ops/client";
import { customerPath } from "@/lib/ops/customers";
import { describeChange, featurePath, isFeatureKey, shareWords, whoHasIt, type FeatureChange, type FeaturePage } from "@/lib/ops/features";
import { formatTime } from "@/lib/ops/format";

export const metadata: Metadata = { title: "Feature" };

// Shown at once. The rest is one press away.
const NEWEST = 8;

type Params = Promise<{ key: string }>;

export default function OneFeaturePage({ params }: { params: Params }) {
  return (
    <>
      <p>
        <Link href="/features" className="inline-flex items-center gap-1 text-sm font-medium">
          <ChevronLeft className="size-4" aria-hidden /> Features
        </Link>
      </p>
      <Suspense fallback={<Loading />}>
        <Desk params={params} />
      </Suspense>
    </>
  );
}

async function Desk({ params }: { params: Params }) {
  const { key } = await params;
  if (!isFeatureKey(key)) notFound();
  let page: FeaturePage;
  try {
    page = await opsRest<FeaturePage>(`/ops${featurePath(key)}`);
  } catch (error) {
    if (error instanceof OpsRefusal && error.status === 404) notFound();
    return <DataError error={error} />;
  }
  const { feature, may_act, shops, changes } = page;
  // The newest reason it is off, for whoever opens the page because of it.
  const stop = feature.stopped ? changes.find((change) => change.action === "STOP") : undefined;
  return (
    <>
      <h1 className={styles.pageTitle}>{feature.name}</h1>
      <p className={styles.lead}>{feature.about}</p>

      <section aria-label="Now" className="bg-vault ring-foil flex flex-wrap items-end justify-between gap-6 rounded-[2rem] p-6 md:p-8">
        <div className="max-w-xl min-w-0">
          <p className="text-vault-muted text-sm">Now</p>
          <p className="font-display mt-1 text-[2rem] leading-tight text-balance md:text-[2.6rem]">{whoHasIt(feature)}</p>
          {stop ? (
            <p className="text-vault-muted mt-2 text-sm break-words">
              {stop.by ?? "It turned itself off"}, {formatTime(stop.at)}
              {stop.note && `. ${stop.note}`}
            </p>
          ) : (
            <p className="text-vault-muted mt-2 text-sm text-pretty">If you turn it off: {feature.off.charAt(0).toLowerCase() + feature.off.slice(1)}</p>
          )}
        </div>
        {may_act && (feature.stopped ? <StartFeature feature={feature} who={whoHasIt({ ...feature, stopped: false })} /> : <StopFeature feature={feature} />)}
      </section>
      {!may_act && <p className={styles.muted}>Your role can look, but not change a switch.</p>}

      <section className={styles.section}>
        <div className="flex flex-wrap items-center justify-between gap-3">
          <h2 className={styles.sectionTitle}>Who has it</h2>
          {may_act && <ChooseShop feature={feature} />}
        </div>
        {feature.stopped && <p className="text-muted-foreground text-sm">It is off for everyone. This is what counts once it is on again.</p>}
        <ul className="divide-y text-sm">
          <li className="flex min-h-14 flex-wrap items-center justify-between gap-x-4 gap-y-2 py-2.5">
            <p className="font-medium">{shareWords(feature.percentage)}</p>
            {may_act && <ShareOfShops feature={feature} share={feature.percentage} />}
          </li>
          {shops.map((shop) => (
            <li key={shop.id} className="flex min-h-14 flex-wrap items-center justify-between gap-x-4 gap-y-2 py-2.5">
              <p className="flex min-w-0 flex-wrap items-center gap-x-3 gap-y-1">
                <Link href={customerPath("merchant", shop.id)} className="font-medium break-words underline-offset-4 hover:underline">
                  {shop.name}
                </Link>
                <span className="text-muted-foreground">{shop.mode.toLowerCase()}</span>
                <StatusBadge status={shop.on ? "active" : "off"} label={shop.on ? "Has it" : "Does not have it"} />
              </p>
              {may_act && <ShopSwitch feature={feature} shop={shop} on={shop.on} chosen />}
            </li>
          ))}
        </ul>
      </section>

      <section className={styles.section}>
        <h2 className={styles.sectionTitle}>What was changed</h2>
        {changes.length === 0 ? <Empty>Nobody has touched it yet.</Empty> : <History changes={changes.slice(0, NEWEST)} />}
        {changes.length > NEWEST && (
          <details className="text-sm">
            <summary className="cursor-pointer py-2 font-medium">Show older</summary>
            <History changes={changes.slice(NEWEST)} />
          </details>
        )}
      </section>
    </>
  );
}

function History({ changes }: { changes: FeatureChange[] }) {
  return (
    <ol className="divide-y text-sm">
      {changes.map((change) => (
        <li key={change.id} className="space-y-0.5 py-3">
          <p className="font-medium break-words">{describeChange(change)}</p>
          {change.note && <p className="break-words whitespace-pre-line">{change.note}</p>}
          <p className="text-muted-foreground text-xs">
            {change.by ?? "By itself"}, {formatTime(change.at)}
          </p>
        </li>
      ))}
    </ol>
  );
}
