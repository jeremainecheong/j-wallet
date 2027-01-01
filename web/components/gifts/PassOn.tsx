"use client";

import { useState, useSyncExternalStore } from "react";
import { toast } from "sonner";
import { Check, Copy, Send } from "@/components/icons";
import { Button } from "@/components/ui/button";

const never = () => () => {};

// Two ways to hand something on: the phone's own share sheet where there is one, and copying.
export function PassOn({ text, url, label = "Copy the link", share = true }: { text: string; url: string; label?: string; share?: boolean }) {
  const [copied, setCopied] = useState(false);
  const able = useSyncExternalStore(never, () => typeof navigator.share === "function", () => false);
  const canShare = share && able;
  const copy = async () => {
    try {
      await navigator.clipboard.writeText(url);
      setCopied(true);
      setTimeout(() => setCopied(false), 1500);
    } catch {
      toast.error("Could not copy. Select it and copy it by hand.");
    }
  };
  return (
    <div className="flex flex-wrap gap-2">
      {canShare && (
        <Button type="button" size="lg" className="flex-1" onClick={() => navigator.share({ text, url }).catch(() => {}) /* closing the share sheet is not a failure */}>
          <Send /> Send it
        </Button>
      )}
      <Button type="button" size="lg" variant={canShare || !share ? "outline" : "default"} className="flex-1" onClick={() => void copy()}>
        {copied ? <Check /> : <Copy />} <span aria-live="polite">{copied ? "Copied" : label}</span>
      </Button>
    </div>
  );
}
