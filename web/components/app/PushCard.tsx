"use client";

import { useEffect, useState } from "react";
import { Bell, Loader2 } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { isPutOff, putOff } from "@/lib/app/later";
import { isInstalled } from "@/lib/app/platform";
import { isOnHere, pushStatus, pushWay, type PushApi } from "@/lib/app/push";
import { useTurnOnPush } from "./useTurnOnPush";

// Whether to offer notifications now. The browser asks only once, so we ask first, and only someone who is not deciding
// about the home screen at the same moment. "Not now" holds for two months.
export function offersPush(api: PushApi, who: string): boolean {
  if (pushWay() !== "ready" || isOnHere(api.audience, who) || isPutOff("push")) return false;
  return isInstalled() || !window.matchMedia("(pointer: coarse)").matches || isPutOff("install");
}

// The offer itself, where notifications have just become useful: the page decides that by rendering it.
export function PushCard({ api, who, title, children }: { api: PushApi; who: string; title: string; children: React.ReactNode }) {
  const [key, setKey] = useState<string | null>(null);
  const { busy, turnOn } = useTurnOnPush(api, who, () => setKey(null));

  useEffect(() => {
    if (!offersPush(api, who)) return;
    let left = false;
    pushStatus(api, who)
      .then((settings) => !left && !settings.on && setKey(settings.key))
      .catch(() => {}); // Asked again another day.
    return () => {
      left = true;
    };
  }, [api, who]);

  if (!key) return null;
  return (
    <section aria-label="Notifications" className="bg-accent rise-in flex items-start gap-4 rounded-[1.25rem] p-5" data-testid="push-card">
      <Bell className="mt-0.5 size-8 shrink-0" aria-hidden />
      <div className="min-w-0 flex-1">
        <h2 className="font-semibold">{title}</h2>
        <p className="text-muted-foreground mt-0.5 text-sm text-pretty">{children}</p>
        <div className="mt-3 flex flex-wrap gap-2">
          <Button size="sm" onClick={() => void turnOn(key)} disabled={busy}>
            {busy && <Loader2 className="animate-spin" />} Turn on
          </Button>
          <Button
            size="sm"
            variant="ghost"
            onClick={() => {
              putOff("push");
              setKey(null);
            }}
          >
            Not now
          </Button>
        </div>
      </div>
    </section>
  );
}
