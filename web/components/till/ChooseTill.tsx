"use client";

import { AlertCircle, MapPin } from "@/components/icons";
import { Alert, AlertDescription } from "@/components/ui/alert";
import type { Register } from "@/lib/till/types";
import { usePlace } from "./usePlace";

// A device says once which till it is. Its sales then count for that till and the place it stands at.
export function ChooseTill({ shop, registers }: { shop: string; registers: Register[] }) {
  const { busy, problem, choose } = usePlace(shop);
  const places = new Map<string, Register[]>();
  for (const register of registers) {
    const place = register.location_name ?? "";
    places.set(place, [...(places.get(place) ?? []), register]);
  };
  return (
    <div className="view-in mx-auto w-full max-w-3xl px-4 py-10 md:py-16">
      <h1 className="font-display text-center text-[2.1rem] leading-[1.06] md:text-[2.75rem]">Which till is this?</h1>
      <p className="text-muted-foreground mx-auto mt-2 max-w-md text-center text-pretty">You choose once. What this device sells then counts for that till.</p>
      {problem && (
        <Alert variant="destructive" className="mt-6">
          <AlertCircle />
          <AlertDescription>{problem}</AlertDescription>
        </Alert>
      )}
      <div className="mt-8 space-y-8" aria-busy={busy}>
        {[...places].map(([place, tills]) => (
          <section key={place}>
            {place && (
              <h2 className="text-muted-foreground mb-3 flex items-center gap-2 text-sm font-medium">
                <MapPin className="size-4" aria-hidden /> {place}
              </h2>
            )}
            <ul className="big-text:grid-cols-1 grid grid-cols-2 gap-3 sm:grid-cols-3">
              {tills.map((till) => (
                <li key={till.id}>
                  <button
                    type="button"
                    disabled={busy}
                    onClick={() => choose(till.id)}
                    className="bg-accent pressable focus-visible:ring-ring/60 flex min-h-28 w-full items-center justify-center rounded-[1.25rem] p-4 text-center text-lg font-semibold tracking-tight break-words outline-none focus-visible:ring-[3px] disabled:opacity-60"
                  >
                    {till.name}
                  </button>
                </li>
              ))}
            </ul>
          </section>
        ))}
      </div>
    </div>
  );
}
