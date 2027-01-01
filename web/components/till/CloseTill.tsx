"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useRef, useState } from "react";
import { ArtIcon } from "@/components/art-icons";
import { AlertCircle, Loader2 } from "@/components/icons";
import { Alert, AlertDescription } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { restMoney } from "@/lib/merchant/format";
import { TillError, tillFetch } from "@/lib/till/browser";
import { useSaved } from "@/lib/till/store";
import type { Closing } from "@/lib/till/types";
import { closingRows } from "./ClosingFigures";

const count = (many: number, one: string) => `${many} ${many === 1 ? one : `${one}s`}`;

// Counts what this till took since the last time and fixes it. place: what the till is called. working: who has not gone home.
export function CloseTill({ shop, place, now, working }: { shop: string; place: string; now: Closing; working: string[] }) {
  const router = useRouter();
  const [{ sale }] = useSaved(shop);
  const id = useRef<string>(null);
  const [closed, setClosed] = useState<Closing | null>(null);
  const [problem, setProblem] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  const close = async () => {
    setBusy(true);
    setProblem(null);
    try {
      id.current ??= crypto.randomUUID();
      const closing = await tillFetch<Closing>(shop, "/closings", { method: "POST", body: { id: id.current } });
      if (closing.money) return router.push(`/till/day/closings/${closing.id}`);
      setClosed(closing);
    } catch (error) {
      setProblem(error instanceof TillError ? error.message : "Something went wrong.");
    }
    setBusy(false);
  };

  if (closed) {
    return (
      <Message title="The day is closed">
        {`${place} counted ${count(closed.sales, "sale")}${closed.refunds ? ` and ${count(closed.refunds, "refund")}` : ""}. The next sale starts a new day.`}
      </Message>
    );
  }
  if (now.sales + now.refunds === 0) return <Message title="Nothing to close">{`${place} sold nothing since the last time.`}</Message>;
  return (
    <section className="bg-accent mx-auto w-full max-w-md rounded-[1.75rem] p-6 md:p-8">
      <h2 className="text-[1.15rem] font-semibold tracking-tight">{place}</h2>
      {now.money && (
        <>
          <p className="text-muted-foreground mt-4 text-sm">Taken</p>
          <p className="tabular big-text:text-[12vw] mt-1.5 text-[3.25rem] leading-none font-semibold tracking-[-0.045em]">{restMoney(now.money.taken, now.currency)}</p>
        </>
      )}
      <dl className="divide-foreground/10 border-foreground/10 mt-6 divide-y border-y">
        {closingRows(now).map(([label, value]) => (
          <div key={label} className="flex justify-between gap-6 py-2.5">
            <dt>{label}</dt>
            <dd className="tabular text-right font-medium">{value}</dd>
          </div>
        ))}
      </dl>
      {(sale || working.length > 0) && (
        <ul className="bg-background mt-5 space-y-2 rounded-[0.875rem] p-4 text-sm text-pretty">
          {sale && <li>A customer still has a sale open. If they pay after this, it counts for the next day.</li>}
          {working.length > 0 && <li>{`Still at work: ${working.join(", ")}. Their hours go on until they end work.`}</li>}
        </ul>
      )}
      {problem && (
        <Alert variant="destructive" className="mt-5">
          <AlertCircle />
          <AlertDescription>{problem}</AlertDescription>
        </Alert>
      )}
      <Button size="xl" className="mt-6 w-full" disabled={busy} onClick={close}>
        {busy && <Loader2 className="animate-spin" />}
        Close the day
      </Button>
      <p className="text-muted-foreground mt-3 text-center text-sm text-pretty">These totals are then fixed. The till can go on selling.</p>
    </section>
  );
}

function Message({ title, children }: { title: string; children: string }) {
  return (
    <section className="mx-auto flex w-full max-w-md flex-col items-center px-6 py-12 text-center">
      <ArtIcon name="receipt" className="mb-5 size-40" />
      <h2 className="font-display text-[2.1rem] leading-[1.06]">{title}</h2>
      <p className="text-muted-foreground mt-2 max-w-xs text-pretty">{children}</p>
      <Button asChild variant="outline" className="mt-6">
        <Link href="/till">Back to selling</Link>
      </Button>
    </section>
  );
}
