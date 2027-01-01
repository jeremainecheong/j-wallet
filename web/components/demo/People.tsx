"use client";

import Image from "next/image";
import { ShopMark } from "@/components/brand/ShopMark";
import { ArrowRight, Loader2 } from "@/components/icons";
import { Lockup } from "@/components/shell/Logo";
import { DEMO_ROLES, type DemoRole } from "@/lib/demo/config";
import { shopLook } from "@/lib/shopLook";
import { cn } from "@/lib/utils";
import { useEnter } from "./useEnter";

// The cast, as invented as their photographs (DESIGN.md).
const CAST: Record<DemoRole, { who: string; what: string; picture: string }> = {
  buyer: { who: "Ines Calder, a customer", what: "Pay, earn stamps and split the bill.", picture: "ines" },
  merchant: { who: "Rowan Ashdown, who runs Fern & Field", what: "Ring up a sale and see who came back.", picture: "owner" },
  operator: { who: "Nadia Brook, in the back office", what: "Stop a thief and see that every dollar adds up.", picture: "support" },
};

const SHOP = "Fern & Field";

// What each of them carries: her own card, the shop's, and a pass for the back office. Tucked behind the lower edge of the
// photograph, it comes out when the pointer is on it, as the shops' cards on the homepage do.
function Carries({ role }: { role: DemoRole }) {
  const look = shopLook(SHOP);
  return {
    buyer: (
      <Carried style={{ background: "url(/art/wallet/card-pay.webp) 0 0 / 100% auto", color: "#3f5544" }}>
        <Lockup className="text-xl" />
        <span>Ines Calder</span>
      </Carried>
    ),
    merchant: (
      <Carried style={{ background: look.card, color: look.ink }}>
        <span className="flex items-center gap-2.5">
          <ShopMark name={SHOP} className="size-9 text-lg" /> {SHOP}
        </span>
        <span className="font-normal">Owner</span>
      </Carried>
    ),
    operator: (
      <Carried style={{ background: "#1f2e4a", color: "#ffffff" }}>
        <Lockup className="text-xl" />
        <span className="font-normal">Back office</span>
      </Carried>
    ),
  }[role];
}

const Carried = ({ style, children }: { style: React.CSSProperties; children: React.ReactNode }) => (
  <span
    aria-hidden
    className="shop-photo-card on-hover absolute inset-x-5 bottom-5 flex h-16 items-center justify-between gap-3 rounded-2xl px-4 font-semibold tracking-tight shadow-[0_18px_36px_-14px_#161a17b3,inset_0_1px_#ffffff73] max-md:hidden"
    style={style}
  >
    {children}
  </span>
);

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
              className={cn(
                "shop-photo group focus-visible:ring-ring/60 flex w-full items-center gap-4 rounded-[1.75rem] text-left outline-none transition-opacity focus-visible:ring-[3px] md:block",
                entering !== role && "disabled:opacity-60",
              )}
            >
              <span className="relative block size-24 shrink-0 overflow-clip rounded-[1.25rem] md:h-95 md:w-full md:rounded-[1.75rem]">
                <Image
                  src={`/art/photos/person-${picture}.webp`}
                  width={1200}
                  height={1500}
                  sizes="(min-width: 80rem) 25rem, (min-width: 48rem) 33vw, 6rem"
                  alt=""
                  className="size-full object-cover object-[50%_20%] transition-transform duration-700 ease-out group-hover:scale-[1.03] motion-reduce:transition-none"
                />
                <Carries role={role} />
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
