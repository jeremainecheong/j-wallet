"use client";

import { useRouter } from "next/navigation";
import { startTransition, useState } from "react";
import { toast } from "sonner";
import { startOver } from "@/app/demo/actions";
import { RotateCcw } from "@/components/icons";
import { reach } from "@/lib/reach";
import { cn } from "@/lib/utils";

// Asks once more before it clears the world for everyone in it.
export function StartOver({ className }: { className?: string }) {
  const router = useRouter();
  const [asking, setAsking] = useState(false);
  const [busy, setBusy] = useState(false);

  async function go() {
    if (!asking) return setAsking(true);
    setBusy(true);
    const { ok } = await reach(() => startOver());
    if (!ok) toast.error("The demo could not start over just now.");
    startTransition(() => {
      if (ok) router.push("/demo");
      setBusy(false);
      setAsking(false);
    });
  }

  return (
    <button
      type="button"
      disabled={busy}
      onClick={go}
      onBlur={() => setAsking(false)}
      className={cn("text-muted-foreground hover:text-foreground inline-flex items-center gap-1.5 py-1 text-sm disabled:opacity-60", className)}
    >
      <RotateCcw className="size-4" /> {asking ? "Clear everything? Press again" : "Start over"}
    </button>
  );
}
