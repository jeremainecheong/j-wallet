"use client";

import Image from "next/image";
import { ArrowRight, Loader2 } from "@/components/icons";
import { DEMO_ROLES, type DemoRole } from "@/lib/demo/config";
import { useEnter } from "./useEnter";

// The cast, as invented as their photographs (DESIGN.md).
const CAST: Record<DemoRole, { who: string; what: string; picture: string }> = {
  buyer: { who: "Ines Calder, a customer", what: "Pay, earn stamps and split the bill.", picture: "ines" },
  merchant: { who: "Rowan Ashdown, who runs Fern & Field", what: "Ring up a sale and see who came back.", picture: "owner" },
  operator: { who: "Nadia Brook, in the back office", what: "Stop a thief and see that every dollar adds up.", picture: "support" },
};

// The three people to be: the whole picture is the button.
export function People() {
  const { enter, entering } = useEnter();
  return (
    <ul className="grid gap-x-5 gap-y-3 md:grid-cols-3">
      {DEMO_ROLES.map((role) => {
        const { who, what, picture } = CAST[role];
        return (
          <li key={role}>
            <button
              type="button"
              disabled={entering !== null}
              onClick={() => void enter(role)}
              className="group focus-visible:ring-ring/60 flex w-full items-center gap-4 rounded-[1.75rem] text-left outline-none focus-visible:ring-[3px] disabled:opacity-60 md:block"
            >
              <span className="block size-24 shrink-0 overflow-clip rounded-[1.25rem] md:h-95 md:w-full md:rounded-[1.75rem]">
                <Image
                  src={`/art/photos/person-${picture}.webp`}
                  width={1200}
                  height={1500}
                  sizes="(min-width: 80rem) 25rem, (min-width: 48rem) 33vw, 6rem"
                  alt=""
                  className="size-full object-cover object-[50%_20%] transition-transform duration-700 ease-out group-hover:scale-[1.03] motion-reduce:transition-none"
                />
              </span>
              <span className="flex min-w-0 flex-1 items-start justify-between gap-3 md:mt-4 md:pr-1">
                <span>
                  <span className="block text-lg leading-snug font-semibold tracking-tight text-balance">{who}</span>
                  <span className="text-muted-foreground mt-0.5 block text-[0.95rem] leading-snug text-pretty">{what}</span>
                </span>
                {entering === role ? <Loader2 className="mt-0.5 size-5 shrink-0 animate-spin" /> : <ArrowRight className="text-muted-foreground mt-0.5 size-5 shrink-0 transition-transform group-hover:translate-x-1 motion-reduce:transition-none" />}
              </span>
            </button>
          </li>
        );
      })}
    </ul>
  );
}
