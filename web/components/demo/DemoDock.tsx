"use client";

import Link from "next/link";
import { usePathname, useRouter } from "next/navigation";
import { useEffect, useId, useRef, useState } from "react";
import { toast } from "sonner";
import { Coin } from "@/components/brand/Coin";
import { ArrowRight, ChevronDownIcon, ChevronUpIcon, Loader2, Mail } from "@/components/icons";
import { DEMO_ROLES, PERSONAS, roleAt, type DemoEvent } from "@/lib/demo/config";
import { concerns, headline } from "@/lib/demo/feed";
import { currentTour, keepTour } from "@/lib/demo/tour";
import { cn } from "@/lib/utils";
import { LiveFeed, usd } from "./LiveFeed";
import { StartOver } from "./StartOver";
import { TourCard, useTour } from "./TourCard";
import { useDemoLive } from "./useDemoLive";
import { useEnter } from "./useEnter";

const REFRESH_EVERY = 5000;

// The demo's own control, floating over every page: who you are, what just happened, and the way to be someone else.
export function DemoDock() {
  const pathname = usePathname();
  const router = useRouter();
  const role = roleAt(pathname);
  const tour = useTour();
  const [open, setOpen] = useState(false);
  const { enter, entering } = useEnter();
  const [told, setTold] = useState<number | null>(null);
  const refreshed = useRef(0);
  const box = useRef<HTMLDivElement>(null);
  const panelId = useId();

  // Pages show what just happened without being asked to.
  const { status, events, shared } = useDemoLive(role, role !== null, (fresh: DemoEvent[]) => {
    const mine = fresh.filter((event) => concerns(event, role));
    if (mine.length === 0) return;
    if (role === "buyer") {
      window.dispatchEvent(new Event("jwallet:changed"));
      for (const gift of mine.filter((event) => event.to === PERSONAS.buyer.name)) toast.success(`${headline(gift, role)}: ${usd(gift.amount)}`);
    } else if (Date.now() - refreshed.current > REFRESH_EVERY) {
      refreshed.current = Date.now();
      router.refresh();
    }
  });

  // Someone started the world over, so nobody's session lives on.
  const building = status !== null && status.state !== "ready";
  useEffect(() => {
    if (!building || (!role && !currentTour())) return;
    keepTour(null);
    router.replace("/demo");
  }, [role, building, router]);

  useEffect(() => {
    if (!open) return;
    const onKey = (event: KeyboardEvent) => event.key === "Escape" && setOpen(false);
    const onPress = (event: PointerEvent) => !box.current?.contains(event.target as Node) && setOpen(false);
    window.addEventListener("keydown", onKey);
    window.addEventListener("pointerdown", onPress);
    return () => {
      window.removeEventListener("keydown", onKey);
      window.removeEventListener("pointerdown", onPress);
    };
  }, [open]);

  // On a phone, news about the person being played shows for a moment, then the pill tucks itself away to a coin. At
  // checkout and the till it stays a coin, above the pinned button.
  const latest = events[0];
  const latestId = latest?.id ?? null;
  useEffect(() => {
    if (latestId === null) return;
    const timer = window.setTimeout(() => setTold(latestId), 4500);
    return () => window.clearTimeout(timer);
  }, [latestId]);
  const mine = latest !== undefined && concerns(latest, role);
  const checkout = /^\/(checkout|pay|t)\/|^\/till$/.test(pathname);
  const tucked = !open && (!mine || checkout || told === latestId);

  // A page nobody owns has a guide only when the tour comes by it.
  const guided = tour !== null && pathname !== "/demo";
  if (!role && !guided) return null;

  return (
    <div
      ref={box}
      className={cn(
        "print:hidden pointer-events-none fixed inset-x-3 z-40 flex flex-col items-center gap-2 md:bottom-5",
        pathname === "/wallet"
          ? "bottom-[calc(max(0.75rem,env(safe-area-inset-bottom))+4.75rem)]"
          : checkout
            ? "bottom-[calc(max(1.25rem,env(safe-area-inset-bottom))+7rem)]"
            : "bottom-[max(0.75rem,env(safe-area-inset-bottom))]",
        guided && "lg:inset-x-auto lg:right-6 lg:w-[22rem]",
      )}
    >
      {guided && <TourCard tour={tour} />}
      {open && role && !guided && (
        <div
          id={panelId}
          role="group"
          aria-label="Demo"
          className="bg-vault ring-foil view-in pointer-events-auto max-h-[70dvh] w-full max-w-sm overflow-y-auto rounded-3xl p-5 shadow-2xl"
        >
          <p className="text-vault-muted text-xs font-medium tracking-widest uppercase">Look around as</p>
          <ul className="mt-2 space-y-1">
            {DEMO_ROLES.map((key) => (
              <li key={key}>
                <button
                  type="button"
                  disabled={entering !== null}
                  onClick={() => void enter(key).then(() => window.dispatchEvent(new Event("jwallet:changed")))}
                  className="pressable focus-visible:ring-gold/60 flex w-full items-center gap-3 rounded-2xl p-2 text-left outline-none hover:bg-white/8 focus-visible:ring-[3px] disabled:opacity-60"
                >
                  <Coin name={PERSONAS[key].name} className="size-9 text-sm" />
                  <span className="min-w-0 flex-1">
                    <span className="block truncate text-sm font-medium">{PERSONAS[key].name}</span>
                    <span className="text-vault-muted block text-xs">{PERSONAS[key].title}</span>
                  </span>
                  {entering === key ? <Loader2 className="size-4 animate-spin" /> : key === role && <span className="text-vault-muted text-xs">You are here</span>}
                </button>
              </li>
            ))}
          </ul>

          <p className="text-vault-muted mt-5 text-xs font-medium tracking-widest uppercase">Worth a try here</p>
          <ul className="mt-1 text-sm">
            {PERSONAS[role].tries.map(({ text, href }) => (
              <li key={href}>
                <Link href={href} onClick={() => setOpen(false)} className="focus-visible:ring-gold/60 flex items-center justify-between gap-3 rounded-lg py-2 outline-none hover:underline hover:underline-offset-4 focus-visible:ring-[3px]">
                  {text} <ArrowRight className="text-vault-muted size-4 shrink-0" />
                </Link>
              </li>
            ))}
          </ul>

          <p className="text-vault-muted mt-5 text-xs font-medium tracking-widest uppercase">Happening now</p>
          <div className="mt-1">
            <LiveFeed events={events} role={role} limit={3} />
          </div>

          <div className="mt-3 flex items-center justify-between border-t border-white/10 pt-3 text-sm">
            <Link href="/inbox" onClick={() => setOpen(false)} className="text-vault-muted hover:text-vault-foreground inline-flex items-center gap-1.5 py-1">
              <Mail className="size-4" /> Everyone&apos;s email
            </Link>
            <Link href="/demo" onClick={() => setOpen(false)} className="text-vault-muted hover:text-vault-foreground py-1">
              All demos
            </Link>
            {!shared && <StartOver />}
          </div>
        </div>
      )}

      {role && !guided && (
        <button
          type="button"
          aria-expanded={open}
          aria-controls={open ? panelId : undefined}
          onClick={() => setOpen((is) => !is)}
          className={cn(
            "bg-vault pressable focus-visible:ring-gold/60 pointer-events-auto flex h-11 max-w-full items-center gap-2.5 rounded-full py-1 pr-4 pl-1.5 text-sm shadow-[0_18px_40px_-16px_oklch(0.15_0_0/0.7)] ring-1 ring-white/12 outline-none focus-visible:ring-[3px]",
            tucked && "max-md:gap-1 max-md:self-end max-md:pr-2.5",
          )}
        >
          <span className="sr-only">Demo controls. </span>
          {latest ? (
            <span key={latest.id} className="view-in flex min-w-0 items-center gap-2.5">
              <Coin name={latest.kind === "refund" ? latest.shop : latest.buyer} className="size-8 text-xs" />
              <span className={cn("truncate", tucked && "max-md:hidden")}>{headline(latest, role)}</span>
              <span className={cn("tabular font-medium", tucked && "max-md:hidden")}>{usd(latest.amount)}</span>
            </span>
          ) : (
            <span className="flex min-w-0 items-center gap-2.5">
              <Coin name={PERSONAS[role].name} className="size-8 text-xs" />
              <span className="max-md:hidden">Demo</span>
            </span>
          )}
          {open ? <ChevronDownIcon className="size-4 shrink-0" /> : <ChevronUpIcon className="size-4 shrink-0" />}
        </button>
      )}
    </div>
  );
}
