"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useEffect, useSyncExternalStore } from "react";
import { ArrowRight, Loader2, X } from "@/components/icons";
import { useHere } from "@/components/shell/useHere";
import { Button } from "@/components/ui/button";
import { currentTour, keepTour, onTour, STEPS, type Tour } from "@/lib/demo/tour";
import { cn } from "@/lib/utils";
import { useEnter } from "./useEnter";

const LOOK_EVERY = 1200;

export const useTour = () => useSyncExternalStore(onTour, currentTour, () => null);

// The guide through one sale: whose eyes these are, what to look at, and the way to the next pair of eyes.
export function TourCard({ tour }: { tour: Tour }) {
  const router = useRouter();
  const pathname = useHere();
  const { enter, entering } = useEnter();
  const step = STEPS[tour.step];
  const here = step.at(tour);
  const lost = pathname !== here.split("?")[0];
  const waiting = tour.step === 0 && !tour.paymentId;
  usePaid(tour, waiting);
  useRoomBelow();

  async function on() {
    const next = STEPS[tour.step + 1];
    if (!next) {
      keepTour(null);
      router.push("/demo");
      return;
    }
    const moved = { ...tour, step: tour.step + 1 };
    if (next.role && !(await enter(next.role, next.at(moved)))) return;
    keepTour(moved);
    if (!next.role) router.push(next.at(moved));
  }

  return (
    <section
      aria-label="Follow one sale"
      className="bg-vault view-in pointer-events-auto w-full max-w-md rounded-3xl p-4 shadow-2xl sm:p-5"
    >
      <div className="flex items-center gap-1.5">
        <p className="sr-only">
          Step {tour.step + 1} of {STEPS.length}
        </p>
        {STEPS.map(({ title }, i) => (
          <span key={title} aria-hidden className={cn("h-1 flex-1 rounded-full transition-colors", i <= tour.step ? "bg-gold" : "bg-white/15")} />
        ))}
        <button
          type="button"
          aria-label="Leave the tour"
          onClick={() => keepTour(null)}
          className="text-vault-muted hover:text-vault-foreground focus-visible:ring-gold/60 -my-2 -mr-2 ml-1 grid size-9 place-items-center rounded-full outline-none focus-visible:ring-[3px]"
        >
          <X className="size-4" />
        </button>
      </div>
      <div className="mt-2" aria-live="polite">
        <p className="font-medium">{tour.step === 0 && !waiting ? "Paid" : step.title}</p>
        <p className="text-vault-muted mt-0.5 text-sm text-pretty">
          {tour.step === 0 && !waiting ? "The same sale is on the shop’s screen already." : step.text}
        </p>
      </div>
      {lost ? (
        <Button asChild variant="vault" className="mt-3 w-full">
          <Link href={here}>Back to your sale</Link>
        </Button>
      ) : (
        !waiting && (
          <Button variant="gold" className="mt-3 w-full" disabled={entering !== null} onClick={() => void on()}>
            {step.next} {entering ? <Loader2 className="animate-spin" /> : <ArrowRight />}
          </Button>
        )
      )}
    </section>
  );
}

const ROOM = "max-lg:pb-52";

// Lets the end of the page be scrolled clear of the card. On a wide screen it stands in the corner, beside the page.
function useRoomBelow() {
  useEffect(() => {
    document.body.classList.add(ROOM);
    return () => document.body.classList.remove(ROOM);
  }, []);
}

// Notices when the visitor has paid, whichever way they did it.
function usePaid(tour: Tour, waiting: boolean) {
  useEffect(() => {
    if (!waiting) return;
    const abort = new AbortController();
    let timer: number | undefined;
    const look = async () => {
      if (document.visibilityState === "visible") {
        try {
          const response = await fetch(`/demo/sales/${tour.orderId}`, { signal: abort.signal });
          // The world started over, and the order went with it.
          if (response.status === 404) return keepTour(null);
          const sale = response.ok ? ((await response.json()) as { paid: boolean; payment_id: string | null }) : null;
          if (sale?.paid && sale.payment_id) return keepTour({ ...tour, paymentId: sale.payment_id });
        } catch {
          // Asked again below.
        }
      }
      if (!abort.signal.aborted) timer = window.setTimeout(look, LOOK_EVERY);
    };
    void look();
    return () => {
      abort.abort();
      window.clearTimeout(timer);
    };
  }, [tour, waiting]);
}
