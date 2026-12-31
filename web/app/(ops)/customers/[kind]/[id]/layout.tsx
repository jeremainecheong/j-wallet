import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { Suspense } from "react";
import { Coin } from "@/components/brand/Coin";
import { ChevronLeft, ShieldAlert } from "@/components/icons";
import { ShopSwitch } from "@/components/ops/FeatureControls";
import { DataError, Loading } from "@/components/ops/parts";
import { AllowButton, StopButton } from "@/components/ops/StopControls";
import { ui as styles } from "@/components/ops/ui";
import { StatusBadge } from "@/components/StatusBadge";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { OpsRefusal, opsRest } from "@/lib/ops/client";
import {
  blockers,
  bucketLabel,
  customerPath,
  isCustomerKind,
  KIND_LABEL,
  kindLabel,
  nameOf,
  productWords,
  stopReason,
  verificationWords,
  type Customer,
} from "@/lib/ops/customers";
import { BECAUSE, featurePath, type ShopFeature } from "@/lib/ops/features";
import { formatMoney, formatTime, humanize, isUuid } from "@/lib/ops/format";

export const metadata: Metadata = { title: "Customer" };

type Params = Promise<{ kind: string; id: string }>;

// Who they are and where they stand. In the layout rather than the page, so
// moving through the timeline neither loads it nor records it again.
export default function CustomerLayout({ params, children }: { params: Params; children: React.ReactNode }) {
  return (
    <>
      <p>
        <Link href="/customers" className="inline-flex items-center gap-1 text-sm font-medium">
          <ChevronLeft className="size-4" aria-hidden /> Customers
        </Link>
      </p>
      <Suspense fallback={<Loading />}>
        <Standing params={params} />
      </Suspense>
      {children}
    </>
  );
}

async function Standing({ params }: { params: Params }) {
  const { kind, id } = await params;
  if (!isCustomerKind(kind) || !isUuid(id)) notFound();

  let customer: Customer;
  try {
    customer = await opsRest<Customer>(`/ops${customerPath(kind, id)}`);
  } catch (error) {
    if (error instanceof OpsRefusal && error.status === 404) notFound();
    return <DataError error={error} />;
  }
  const name = nameOf(customer);
  const verification = verificationWords(kind, customer.verification);

  return (
    <>
      <header className="flex items-center gap-4 md:gap-5">
        <Coin name={name} className="size-14 text-lg md:size-16 big-text:hidden" />
        <div className="min-w-0 space-y-2">
          <h1 className={`${styles.pageTitle} break-words`}>{name}</h1>
          <p className="text-muted-foreground flex flex-wrap items-center gap-x-3 gap-y-1.5 text-sm">
            <span>{kindLabel(customer)}</span>
            {customer.name && customer.email && <span className="break-all">{customer.email}</span>}
            <StatusBadge status={verification.tone} label={verification.label} />
          </p>
        </div>
      </header>

      <Stops customer={customer} name={name} />
      <div className="grid gap-4 lg:grid-cols-2">
        <Money balances={customer.balances} />
        <Abilities customer={customer} name={name} />
      </div>
      {kind === "merchant" && (
        <Suspense>
          <ShopFeatures shop={{ id, name }} />
        </Suspense>
      )}
      <Facts customer={customer} />
    </>
  );
}

function Stops({ customer, name }: { customer: Customer; name: string }) {
  return customer.products.flatMap(({ product, stops }) =>
    stops.map((stop) => (
      <Alert key={stop.id} variant="destructive">
        <ShieldAlert />
        <AlertTitle className="line-clamp-none">{productWords(product).stopped}</AlertTitle>
        <AlertDescription className="gap-3">
          <span>
            {stopReason(stop.reason)}. {stop.stopped_by && `${stop.stopped_by}, `}
            {formatTime(stop.stopped_at)}.
          </span>
          {stop.note && <span className="text-foreground break-words whitespace-pre-line">{stop.note}</span>}
          {customer.may_act && <AllowButton who={{ kind: customer.kind, id: customer.id, name }} product={product} stopId={stop.id} />}
        </AlertDescription>
      </Alert>
    )),
  );
}

function Money({ balances }: { balances: Customer["balances"] }) {
  return (
    <section aria-label="Their money" className="bg-vault ring-foil rounded-[2rem] p-6 md:p-8">
      {balances.length === 0 ? (
        <p className="text-vault-foreground/80 text-sm">No money has reached them yet.</p>
      ) : (
        <dl className="grid grid-cols-[repeat(auto-fit,minmax(9rem,1fr))] gap-6">
          {balances.map((balance, i) => (
            <div key={balance.bucket + balance.currency} className={i === 0 ? "col-span-full" : undefined}>
              <dt className="text-vault-foreground/70 text-sm">{bucketLabel(balance.bucket)}</dt>
              <dd className={`tabular mt-1 font-semibold tracking-tight break-words ${i === 0 ? "text-[2rem] leading-tight" : "text-lg"}`}>
                {formatMoney(balance.amount_minor, balance.currency)}
              </dd>
            </div>
          ))}
        </dl>
      )}
    </section>
  );
}

function Abilities({ customer, name }: { customer: Customer; name: string }) {
  return (
    <section className={styles.section}>
      <h2 className={styles.sectionTitle}>What they can do</h2>
      <ul className="divide-y text-sm">
        {customer.products.map(({ product, allowed, reasons, stops }) => (
          <li key={product} className="flex min-h-14 flex-wrap items-center justify-between gap-x-4 gap-y-2 py-2.5">
            <div className="min-w-0">
              <p className="font-medium">{productWords(product).can}</p>
              {blockers(reasons) && <p className="text-muted-foreground mt-0.5 text-xs">{blockers(reasons)}</p>}
            </div>
            <span className="flex items-center gap-2">
              <StatusBadge status={stops.length ? "failed" : allowed ? "completed" : "created"} label={stops.length ? "Stopped" : allowed ? "Allowed" : "Not yet"} />
              {customer.may_act && stops.length === 0 && <StopButton who={{ kind: customer.kind, id: customer.id, name }} product={product} />}
            </span>
          </li>
        ))}
      </ul>
      {!customer.may_act && <p className="text-muted-foreground text-xs">Your role can look, but not stop or allow anything.</p>}
    </section>
  );
}

// What shops can use, and whether this one has it. A request of its own, so the rest does not wait.
async function ShopFeatures({ shop }: { shop: { id: string; name: string } }) {
  let found: { features: ShopFeature[]; may_act: boolean };
  try {
    found = await opsRest(`/ops/features?merchant_id=${shop.id}`);
  } catch (error) {
    return <DataError error={error} />;
  }
  return (
    <section className={styles.section}>
      <h2 className={styles.sectionTitle}>Features</h2>
      <ul className="divide-y text-sm">
        {found.features
          .filter((feature) => !feature.inside)
          .map((feature) => (
            <li key={feature.key} className="flex min-h-14 flex-wrap items-center justify-between gap-x-4 gap-y-2 py-2.5">
              <div className="min-w-0 flex-1 basis-40">
                <Link href={featurePath(feature.key)} className="font-medium underline-offset-4 hover:underline">
                  {feature.name}
                </Link>
                <p className="text-muted-foreground mt-0.5 text-xs">{BECAUSE[feature.because]}</p>
              </div>
              <span className="flex flex-wrap items-center gap-2">
                <StatusBadge status={feature.on ? "active" : "off"} label={feature.on ? "On" : "Off"} />
                {/* Off for everyone is not something to undo at one shop. */}
                {found.may_act && !feature.stopped && <ShopSwitch feature={feature} shop={shop} on={feature.on} chosen={feature.because === "shop"} />}
              </span>
            </li>
          ))}
      </ul>
    </section>
  );
}

function Facts({ customer }: { customer: Customer }) {
  const country = customer.country && (new Intl.DisplayNames("en", { type: "region" }).of(customer.country) ?? customer.country);
  return (
    <details className="bg-card border-border/70 rounded-3xl border px-6 py-4">
      <summary className="cursor-pointer text-sm font-medium">More about them</summary>
      <dl className={`${styles.dl} py-4`}>
        <dt>{KIND_LABEL[customer.kind]} number</dt>
        <dd className={styles.mono}>{customer.id}</dd>
        <dt>Joined</dt>
        <dd>{formatTime(customer.joined_at)}</dd>
        <dt>Last signed in</dt>
        <dd>{customer.last_seen_at ? formatTime(customer.last_seen_at) : "Not that we know of"}</dd>
        {country && (
          <>
            <dt>Country</dt>
            <dd>{country}</dd>
          </>
        )}
        {customer.people.map((person) => (
          <div key={person.email + person.role} className="contents">
            <dt>{humanize(person.role)}</dt>
            <dd>
              {person.name}
              {person.name && person.email && ", "}
              {person.email}
            </dd>
          </div>
        ))}
      </dl>
      {customer.details_hidden && <p className="text-muted-foreground text-xs">Names and addresses are shortened for your role.</p>}
    </details>
  );
}
