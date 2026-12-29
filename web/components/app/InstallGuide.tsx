"use client";

import { Phone, Plus, Share } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from "@/components/ui/dialog";

const STEPS = [
  { icon: Share, title: "Tap Share", body: "It is in your browser's bar. If you do not see it, tap the three dots first." },
  { icon: Plus, title: "Choose Add to Home Screen", body: "You may need to scroll down the list, or tap More." },
  { icon: Phone, title: "Tap Add", body: "Then open jwallet from its icon, like any other app." },
];

// An iPhone or iPad has no button we can offer, so we show where theirs is.
export function InstallGuide({ open, onOpenChange }: { open: boolean; onOpenChange: (open: boolean) => void }) {
  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent className="sm:max-w-md">
        <DialogHeader>
          <DialogTitle>Add it to your home screen</DialogTitle>
          <DialogDescription>Three taps, and nothing to download.</DialogDescription>
        </DialogHeader>
        <ol className="grid gap-5 py-2">
          {STEPS.map(({ icon: Icon, title, body }) => (
            <li key={title} className="flex items-start gap-4">
              <span className="bg-muted grid size-11 shrink-0 place-items-center rounded-2xl">
                <Icon className="size-5" aria-hidden />
              </span>
              <span>
                <span className="block font-medium">{title}</span>
                <span className="text-muted-foreground block text-sm">{body}</span>
              </span>
            </li>
          ))}
        </ol>
        <Button size="lg" onClick={() => onOpenChange(false)}>
          Got it
        </Button>
      </DialogContent>
    </Dialog>
  );
}
