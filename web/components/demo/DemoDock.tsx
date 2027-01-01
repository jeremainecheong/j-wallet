"use client";

import Link from "next/link";
import { usePathname, useRouter } from "next/navigation";
import { useEffect, useId, useRef, useState, useSyncExternalStore } from "react";
import { toast } from "sonner";
import { ArrowRight, ChevronDownIcon, ChevronUpIcon, Loader2, Mail } from "@/components/icons";
import { useFreshen } from "@/components/shell/useFreshen";
import { DEMO_ROLES, PERSONAS, roleAt, type DemoEvent } from "@/lib/demo/config";
import { concerns, headline } from "@/lib/demo/feed";
import { currentTour, keepTour } from "@/lib/demo/tour";
import { cn } from "@/lib/utils";
import { LiveFeed, usd } from "./LiveFeed";
import { StartOver } from "./StartOver";
import { TourCard, useTour } from "./TourCard";
import { useDemoLive } from "./useDemoLive";
import { Somebody } from "./Somebody";
import { useEnter } from "./useEnter";

const REFRESH_EVERY = 5000;
const DOCK = "demo-dock";

// A page that is not there is drawn ahead of time, before anybody knows whose address it is, so its HTML has no bar. The
// browser then starts from that, and puts the bar in right after.
const useDrawn = () =>
  useSyncExternalStore(
    () => () => {},
    () => true,
    () => typeof document === "undefined" || document.getElementById(DOCK) !== null,
  );

// The demo's own control, floating over every page: who you are, what just happened, and the way to be someone else.
export function DemoDock() {
  const pathname = usePathname();
  const router = useRouter();
  const role = roleAt(pathname);
  const freshen = useFreshen();
  const tour = useTour();
  const [open, setOpen] = useState(false);
  const { enter, entering } = useEnter();
  const [told, setTold] = useState<number | null>(null);
  const refreshed = useRef(0);
  const box = useRef<HTMLDivElement>(null);
  const panelId = useId();
  const drawn = useDrawn();

  // Pages show what just happened without being asked to.
  const { status, events, shared } = useDemoLive(role, role !== null, (fresh: DemoEvent[]) => {
    const mine = fresh.filter((event) => concerns(event, role));
    if (mine.length === 0) return;
    if (role === "buyer") {
      window.dispatchEvent(new Event("jwallet:changed"));
      for (const gift of mine.filter((event) => event.to === PERSONAS.buyer.name)) toast.success(`${headline(gift, role)}: ${usd(gift.amount)}`);
    } else if (Date.now() - refreshed.current > REFRESH_EVERY) {
      refreshed.current = Date.now();
      void freshen();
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

  // On a phone the bar has room for one thing: news about the person being played for a moment, then their name again.
  const latest = events[0];
  const latestId = latest?.id ?? null;
  useEffect(() => {
    if (latestId === null) return;
    const timer = window.setTimeout(() => setTold(latestId), 4500);
    return () => window.clearTimeout(timer);
  }, [latestId]);
  const news = latest !== undefined && concerns(latest, role) && told !== latestId;
  const checkout = /^\/(checkout|pay|t)\/|^\/till$/.test(pathname);

  // A page nobody owns has a guide only when the tour comes by it.
  const guided = tour !== null && pathname !== "/demo";
  if (!role && !guided) return null;

  if (guided)
    return (
      <div
        className={cn(
          "print:hidden pointer-events-none fixed inset-x-3 z-40 flex flex-col items-center md:bottom-5 lg:inset-x-auto lg:right-6 lg:w-[22rem]",
          pathname === "/wallet"
            ? "bottom-[calc(max(0.75rem,env(safe-area-inset-bottom))+4.75rem)]"
            : checkout
              ? "bottom-[calc(max(1.25rem,env(safe-area-inset-bottom))+7rem)]"
              : "bottom-[max(0.75rem,env(safe-area-inset-bottom))]",
        )}
      >
        <TourCard tour={tour} />
      </div>
    );
  if (!role || !drawn) return null;
  const { name, title } = PERSONAS[role];

  return (
    <div ref={box} id={DOCK} data-dock className="print:hidden relative z-50 bg-[#161a17] pt-[env(safe-area-inset-top)] text-[#f4f6f3]">
      <button
        type="button"
        aria-expanded={open}
        aria-controls={open ? panelId : undefined}
        onClick={() => setOpen((is) => !is)}
        className="flex h-10 w-full items-center gap-3 px-4 text-left text-sm outline-none focus-visible:ring-[3px] focus-visible:ring-[#b9c8b1] focus-visible:ring-inset md:px-5"
      >
        <span className="sr-only">Demo controls. </span>
        <span className={cn("flex min-w-0 shrink-0 items-center gap-2.5", news && "max-md:hidden")}>
          <Somebody name={name} className="size-6 text-[0.65rem]" />
          <span className="font-medium">{name}</span>
          <span className="opacity-65 max-lg:hidden">{title}</span>
        </span>
        {latest && (
          <span key={latest.id} className={cn("view-in flex min-w-0 items-center gap-2.5 motion-reduce:animate-none md:ml-auto", !news && "max-md:hidden")}>
            <span aria-hidden className="size-1.5 shrink-0 rounded-full bg-[#b9c8b1]" />
            <span className="truncate">{headline(latest, role)}</span>
            <span className="tabular font-medium">{usd(latest.amount)}</span>
          </span>
        )}
        <span className={cn("ml-auto flex shrink-0 items-center gap-1.5 font-medium", latest && "md:ml-4")}>
          Demo {open ? <ChevronUpIcon className="size-4" /> : <ChevronDownIcon className="size-4" />}
        </span>
      </button>
      {open && (
        <div
          id={panelId}
          role="group"
          aria-label="Demo"
          className="bg-popover text-popover-foreground ring-foreground/10 view-in absolute top-full right-3 mt-2 max-h-[calc(100dvh-5rem)] w-[min(24rem,calc(100vw-1.5rem))] overflow-y-auto rounded-3xl p-5 shadow-2xl ring-1"
        >
          <p className="text-muted-foreground text-sm font-medium">Look around as</p>
          <ul className="mt-2 space-y-1">
            {DEMO_ROLES.map((key) => (
              <li key={key}>
                <button
                  type="button"
                  disabled={entering !== null}
                  onClick={() => void enter(key).then(() => window.dispatchEvent(new Event("jwallet:changed")))}
                  className="pressable focus-visible:ring-ring flex w-full items-center gap-3 rounded-2xl p-2 text-left outline-none hover:bg-accent focus-visible:ring-[3px] disabled:opacity-60"
                >
                  <Somebody name={PERSONAS[key].name} className="size-9 text-sm" />
                  <span className="min-w-0 flex-1">
                    <span className="block truncate text-sm font-medium">{PERSONAS[key].name}</span>
                    <span className="text-muted-foreground block text-xs">{PERSONAS[key].title}</span>
                  </span>
                  {entering === key ? <Loader2 className="size-4 animate-spin" /> : key === role && <span className="text-muted-foreground text-xs">You are here</span>}
                </button>
              </li>
            ))}
          </ul>

          <p className="text-muted-foreground mt-5 text-sm font-medium">Worth a try here</p>
          <ul className="mt-1 text-sm">
            {PERSONAS[role].tries.map(({ text, href }) => (
              <li key={href}>
                <Link href={href} onClick={() => setOpen(false)} className="focus-visible:ring-ring flex items-center justify-between gap-3 rounded-lg py-2 outline-none hover:underline hover:underline-offset-4 focus-visible:ring-[3px]">
                  {text} <ArrowRight className="text-muted-foreground size-4 shrink-0" />
                </Link>
              </li>
            ))}
          </ul>

          <p className="text-muted-foreground mt-5 text-sm font-medium">Happening now</p>
          <div className="mt-1">
            <LiveFeed events={events} role={role} limit={3} />
          </div>

          <div className="mt-3 flex items-center justify-between border-t  pt-3 text-sm">
            <Link href="/inbox" onClick={() => setOpen(false)} className="text-muted-foreground hover:text-foreground inline-flex items-center gap-1.5 py-1">
              <Mail className="size-4" /> Everyone&apos;s email
            </Link>
            <Link href="/demo" onClick={() => setOpen(false)} className="text-muted-foreground hover:text-foreground py-1">
              All demos
            </Link>
            {!shared && <StartOver />}
          </div>
        </div>
      )}
    </div>
  );
}
