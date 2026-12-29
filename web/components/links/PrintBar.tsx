"use client";

import { Button } from "@/components/ui/button";

// Stays on the screen, never on the paper.
export function PrintBar() {
  return (
    <header className="flex items-center justify-center gap-4 px-4 py-5 print:hidden">
      <p className="text-sm text-neutral-600 dark:text-neutral-400">Fits A4 and Letter.</p>
      <Button onClick={() => window.print()}>Print poster</Button>
    </header>
  );
}
