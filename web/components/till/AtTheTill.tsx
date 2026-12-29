"use client";

import { toast } from "sonner";
import { Coin } from "@/components/brand/Coin";
import { Lock, MapPin, Store } from "@/components/icons";
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuLabel, DropdownMenuTrigger } from "@/components/ui/dropdown-menu";
import type { Person, Register } from "@/lib/till/types";
import { usePlace } from "./usePlace";

const placeText = ({ name, location_name }: Register) => (location_name ? `${location_name}, ${name}` : name);

// Who is selling and where, in the till's bar. One tap hands the till to somebody else.
export function AtTheTill({ shop, person, register, several }: { shop: string; person: Person | null; register: Register | null; several: boolean }) {
  const { busy, leave, choose } = usePlace(shop);
  const go = async (sent: Promise<boolean>) => {
    if (!(await sent)) toast.error("No connection. Try again in a moment.");
  };
  const where = register && placeText(register);
  return (
    <DropdownMenu>
      <DropdownMenuTrigger
        disabled={busy}
        aria-label={[person?.name, where, "change who or where"].filter(Boolean).join(", ")}
        className="focus-visible:ring-ring/60 flex max-w-44 items-center gap-2 rounded-full p-1 text-sm outline-none focus-visible:ring-[3px] disabled:opacity-60 lg:max-w-72"
      >
        {person ? <Coin name={person.name} className="size-8 text-sm" /> : <Store className="mx-1.5 size-5" aria-hidden />}
        <span className="hidden min-w-0 pr-2 text-left leading-tight sm:block">
          <span className="block truncate font-medium">{person?.name ?? register?.name}</span>
          {person && where && <span className="text-vault-muted hidden truncate text-xs lg:block">{where}</span>}
        </span>
      </DropdownMenuTrigger>
      <DropdownMenuContent align="end" className="w-64 rounded-xl p-1.5">
        <DropdownMenuLabel className="font-normal">
          {person && <span className="block truncate font-medium">{person.name}</span>}
          {where && <span className="text-muted-foreground block truncate text-xs">{where}</span>}
        </DropdownMenuLabel>
        {person && (
          <DropdownMenuItem className="rounded-lg py-2" onSelect={() => go(leave())}>
            <Lock /> Somebody else
          </DropdownMenuItem>
        )}
        {several && (
          <DropdownMenuItem className="rounded-lg py-2" onSelect={() => go(choose(null))}>
            <MapPin /> This is another till
          </DropdownMenuItem>
        )}
      </DropdownMenuContent>
    </DropdownMenu>
  );
}
