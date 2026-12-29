"use client";

import Link from "next/link";
import { toast } from "sonner";
import { Coin } from "@/components/brand/Coin";
import { Clock, Lock, MapPin, Receipt, Store } from "@/components/icons";
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuLabel, DropdownMenuTrigger } from "@/components/ui/dropdown-menu";
import { duration } from "@/lib/merchant/hours";
import { registerName } from "@/lib/till/sale";
import type { Person, Register } from "@/lib/till/types";
import { usePlace } from "./usePlace";

const hourOf = (seconds: number) => new Date(seconds * 1000).toLocaleTimeString("en-US", { hour: "numeric", minute: "2-digit" });

// Who is selling and where, in the till's bar. One tap hands the till to somebody else.
export function AtTheTill({ shop, person, register, several, clock }: { shop: string; person: Person | null; register: Register | null; several: boolean; clock: boolean }) {
  const { busy, leave, choose, clockIn, clockOut } = usePlace(shop);
  const go = async (sent: Promise<boolean>) => {
    if (!(await sent)) toast.error("No connection. Try again in a moment.");
  };
  const goHome = async () => {
    const shift = await clockOut();
    if (!shift) toast.error("No connection. Try again in a moment.");
    else if (shift.started && shift.ended) toast.success(`${person?.name} worked ${duration(shift.ended - shift.started)}`);
  };
  const where = register && registerName(register);
  return (
    <DropdownMenu>
      <DropdownMenuTrigger
        disabled={busy}
        className="focus-visible:ring-ring/60 flex max-w-44 items-center gap-2 rounded-full p-1 text-sm outline-none focus-visible:ring-[3px] disabled:opacity-60 lg:max-w-72"
      >
        {person ? <Coin name={person.name} className="size-8 text-sm" /> : <Store className="mx-1.5 size-5" aria-hidden />}
        <span className="sr-only">{[person?.name, where, "change who or where"].filter(Boolean).join(", ")}</span>
        <span aria-hidden className="hidden min-w-0 pr-2 text-left leading-tight sm:block">
          <span className="block truncate font-medium">{person?.name ?? register?.name}</span>
          {person && where && <span className="text-vault-muted hidden truncate text-xs lg:block">{where}</span>}
        </span>
      </DropdownMenuTrigger>
      <DropdownMenuContent align="end" className="w-64 rounded-xl p-1.5">
        <DropdownMenuLabel className="font-normal">
          {person && <span className="block truncate font-medium">{person.name}</span>}
          {where && <span className="text-muted-foreground block truncate text-xs">{where}</span>}
          {person?.working_since && <span className="text-muted-foreground block text-xs">Working since {hourOf(person.working_since)}</span>}
        </DropdownMenuLabel>
        {person && (
          <DropdownMenuItem className="rounded-lg py-2" onSelect={() => go(leave())}>
            <Lock /> Somebody else
          </DropdownMenuItem>
        )}
        {person && clock && (
          <DropdownMenuItem className="rounded-lg py-2" onSelect={() => (person.working_since ? goHome() : go(clockIn()))}>
            <Clock /> {person.working_since ? "End work" : "Start work"}
          </DropdownMenuItem>
        )}
        <DropdownMenuItem asChild className="rounded-lg py-2">
          <Link href="/till/close">
            <Receipt /> End the day
          </Link>
        </DropdownMenuItem>
        {several && (
          <DropdownMenuItem className="rounded-lg py-2" onSelect={() => go(choose(null))}>
            <MapPin /> This is another till
          </DropdownMenuItem>
        )}
      </DropdownMenuContent>
    </DropdownMenu>
  );
}
