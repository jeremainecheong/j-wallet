"use client";

import { useState } from "react";
import { toast } from "sonner";
import { AlertCircle, Loader2 } from "@/components/icons";
import { Time } from "@/components/Time";
import { Button } from "@/components/ui/button";
import type { PassUse, PassesToday } from "@/lib/merchant/subscriptions";
import { TillError, tillFetch } from "@/lib/till/browser";
import { chime } from "@/lib/till/chime";
import { usePasses } from "@/lib/till/passes";
import { useScreenAwake } from "@/lib/till/useScreenAwake";
import { cn } from "@/lib/utils";

const EVERY_MS = 1500;

// What customers used today, as it happens. The newest stands large, because its owner stands at the counter.
export function PassesList({ shop, first, sells }: { shop: string; first: PassesToday; sells: boolean }) {
  const [fresh, setFresh] = useState<string | null>(null);
  const { passes, reached, setPasses } = usePasses(shop, first, EVERY_MS, (uses) => {
    chime();
    setFresh(uses[0].id);
  });
  useScreenAwake(true);

  function undone(use: PassUse) {
    setPasses({ ...passes, uses: passes.uses.map((one) => (one.id === use.id ? use : one)) });
  }

  return (
    <div className="space-y-4">
      {!reached && (
        <p role="alert" className="text-destructive flex items-center gap-2 text-sm font-medium">
          <AlertCircle className="size-5" aria-hidden /> No connection. New ones do not show until it is back.
        </p>
      )}
      <p role="status" className="sr-only">
        {fresh && passes.uses[0] ? `1 ${passes.uses[0].name}, number ${passes.uses[0].number}` : ""}
      </p>
      {passes.uses.length === 0 ? (
        <div className="border-y px-6 py-16 text-center">
          <p className="flex items-center justify-center gap-2.5 text-lg font-semibold tracking-tight">
            <span className="bg-success size-2.5 animate-pulse rounded-full motion-reduce:animate-none" aria-hidden />
            Waiting for the first one today
          </p>
          <p className="text-muted-foreground mx-auto mt-2 max-w-sm text-pretty">When a customer uses their pass at the counter, it shows here with the number on their phone.</p>
        </div>
      ) : (
        <ul className="divide-y border-y" data-testid="passes-today">
          {passes.uses.map((use) => (
            <Use key={use.id} shop={shop} use={use} fresh={use.id === fresh} sells={sells} onUndone={undone} />
          ))}
        </ul>
      )}
    </div>
  );
}

function Use({ shop, use, fresh, sells, onUndone }: { shop: string; use: PassUse; fresh: boolean; sells: boolean; onUndone: (use: PassUse) => void }) {
  const [busy, setBusy] = useState(false);

  async function undo() {
    setBusy(true);
    try {
      onUndone(await tillFetch<PassUse>(shop, `/passes/${use.id}/undo`, { method: "POST" }));
      toast.success("Given back. They can use it again");
    } catch (error) {
      toast.error(error instanceof TillError ? error.message : "Something went wrong.");
    } finally {
      setBusy(false);
    }
  }

  return (
    <li className={cn("flex items-center gap-4 py-4 md:gap-6", fresh && !use.undone_at && "bg-vault text-vault-foreground rise-in my-3 rounded-[1.75rem] border-0 px-6 py-8 md:px-10")}>
      <span className={cn("tabular text-2xl font-semibold tracking-wider", fresh && "text-5xl md:text-6xl", use.undone_at && "text-muted-foreground line-through")}>{use.number}</span>
      <span className="min-w-0 flex-1 text-sm">
        <span className={cn("block truncate font-medium", fresh && "text-lg")}>1 {use.name}</span>
        <span className={cn("block truncate", fresh && !use.undone_at ? "text-vault-muted" : "text-muted-foreground")}>
          {use.plan_name}
          {use.customer_email && `, ${use.customer_email}`}
        </span>
      </span>
      <span className="shrink-0 text-right text-sm">
        <Time at={use.used_at} hour className="tabular block" />
        {use.undone_at ? (
          <span className="text-muted-foreground">Given back</span>
        ) : sells ? (
          <Button size="sm" variant="ghost" className="-mr-3" disabled={busy} onClick={() => void undo()} aria-label={`Give back number ${use.number}`}>
            {busy && <Loader2 className="animate-spin" />}
            Give back
          </Button>
        ) : null}
      </span>
    </li>
  );
}
