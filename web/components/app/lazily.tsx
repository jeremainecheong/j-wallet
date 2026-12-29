"use client";

import { useEffect, useState, type ComponentType, type ReactNode } from "react";
import { toast } from "sonner";
import { Button } from "@/components/ui/button";

type Part<P> = ComponentType<P>;
type Options<P> = { loading?: ReactNode; missing?: ComponentType<P & { onRetry: () => void }> };

// A part of the page whose code arrives on its own. next/dynamic takes the whole page down when that code cannot be had, and
// on a phone the line drops all the time. Here the part goes missing, the page stays, and it is asked for again: when the
// connection is back, when a sheet is opened again, or when the reader says so. Without `missing` it is simply not there.
export function lazily<P extends object>(load: () => Promise<Part<P>>, { loading = null, missing: Missing }: Options<P> = {}): Part<P> {
  let loaded: Part<P> | null = null;
  return function Lazily(props: P) {
    const [Ready, setReady] = useState<Part<P> | null>(() => loaded);
    const [failed, setFailed] = useState(false);
    const [asked, setAsked] = useState(0);
    const open = "open" in props ? props.open : undefined;
    useEffect(() => {
      if (Ready || open === false) return;
      let here = true;
      const ask = () =>
        load()
          .then((part) => {
            loaded = part;
            if (here) setReady(() => part);
          })
          .catch(() => here && setFailed(true));
      ask();
      window.addEventListener("online", ask);
      return () => {
        here = false;
        window.removeEventListener("online", ask);
      };
    }, [Ready, open, asked]);
    if (Ready) return <Ready {...props} />;
    if (!failed) return loading;
    const retry = () => {
      setFailed(false);
      setAsked((count) => count + 1);
    };
    return Missing ? <Missing {...props} onRetry={retry} /> : null;
  };
}

export function PartMissing({ onRetry }: { onRetry: () => void }) {
  return (
    <div role="alert" className="surface flex flex-col items-center gap-4 px-6 py-10 text-center">
      <p className="text-muted-foreground text-pretty">This did not load. Check your connection.</p>
      <Button variant="outline" onClick={onRetry}>
        Try again
      </Button>
    </div>
  );
}

// A sheet that could not open closes again and says why, so the next tap starts over.
export function SheetMissing({ open, onOpenChange, onRetry }: { open: boolean; onOpenChange: (open: boolean) => void; onRetry: () => void }) {
  useEffect(() => {
    if (!open) return;
    toast.error("This did not open. Check your connection and try again.");
    onOpenChange(false);
    onRetry();
  }, [open, onOpenChange, onRetry]);
  return null;
}
