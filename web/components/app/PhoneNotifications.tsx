"use client";

import { useEffect, useState } from "react";
import { toast } from "sonner";
import { lazily, SheetMissing } from "@/components/app/lazily";
import { Bell, Loader2 } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import { Switch } from "@/components/ui/switch";
import { choosePush, pushStatus, pushWay, turnOffPush, turnOnPush, type PushApi, type PushSettings, type PushWay } from "@/lib/app/push";
import { useTurnOnPush } from "./useTurnOnPush";

const InstallGuide = lazily(() => import("./InstallGuide").then((m) => m.InstallGuide), { missing: SheetMissing });

const said = (error: unknown) => void toast.error((error instanceof Error && error.message) || "Could not save that. Try again.");

// Notifications on this device, and which kinds. who: the signed-in person's id. hidden: kinds their role never gets.
export function PhoneNotifications({ api, who, hidden = [], className = "surface" }: { api: PushApi; who: string; hidden?: string[]; className?: string }) {
  const [state, setState] = useState<{ settings: PushSettings; way: PushWay } | "loading" | "failed">("loading");
  const [asked, setAsked] = useState(0);
  const [guide, setGuide] = useState(false);
  const show = (settings: PushSettings) => setState({ settings, way: pushWay() });
  const { busy, turnOn } = useTurnOnPush(api, who, (settings) => (settings ? show(settings) : setAsked((n) => n + 1)));

  useEffect(() => {
    let left = false;
    pushStatus(api, who)
      .then((settings) => !left && setState({ settings, way: pushWay() }))
      .catch(() => !left && setState("failed"));
    return () => {
      left = true;
    };
  }, [api, who, asked]);

  if (state === "loading") return <Skeleton className="h-24 rounded-3xl" />;
  if (state === "failed") {
    return (
      <div className={`${className} flex items-center gap-3 p-4 text-sm`}>
        <span className="text-muted-foreground flex-1">Your notification choices did not load.</span>
        <Button size="sm" variant="outline" onClick={() => setAsked((n) => n + 1)}>
          Try again
        </Button>
      </div>
    );
  }

  const { settings, way } = state;
  const { key, on } = settings;

  // A switch moves at once and moves back if the change could not be saved.
  async function change(next: PushSettings, save: () => Promise<PushSettings | null>) {
    show(next);
    try {
      const saved = await save();
      show(saved ?? settings);
    } catch (error) {
      show(settings);
      said(error);
    }
  }

  async function turnOff() {
    try {
      await turnOffPush(api);
      show({ ...settings, on: false });
    } catch (error) {
      said(error);
    }
  }

  const choose = (category: string, enabled: boolean) =>
    change({ ...settings, preferences: settings.preferences.map((it) => (it.category === category ? { ...it, enabled } : it)) }, () =>
      choosePush(api, category, enabled),
    );

  return (
    <div className={`${className} divide-y px-4`} data-testid="phone-notifications">
      <div className="flex flex-wrap items-center gap-x-4 gap-y-3 py-4">
        <Bell className="size-6 shrink-0" aria-hidden />
        <span className="min-w-0 flex-[1_1_12rem]">
          <span className="block text-sm font-medium">{on ? "On for this device" : "Notifications on this device"}</span>
          <span className="text-muted-foreground block text-sm text-pretty">{explain(key, way, on, api.audience)}</span>
        </span>
        {key && on && (
          <Button size="sm" variant="ghost" onClick={() => void turnOff()}>
            Turn off
          </Button>
        )}
        {key && !on && way === "ready" && (
          <Button size="sm" onClick={() => void turnOn(key)} disabled={busy}>
            {busy && <Loader2 className="animate-spin" />} Turn on
          </Button>
        )}
        {key && !on && way === "install" && (
          <Button size="sm" onClick={() => setGuide(true)}>
            Show me how
          </Button>
        )}
      </div>
      {key && on && (
        <>
          {settings.preferences
            .filter(({ category }) => !hidden.includes(category))
            .map(({ category, title, description, enabled }) => (
              <Choice key={category} name={`push-${category}`} title={title} description={description} on={enabled} onChange={(next) => void choose(category, next)} />
            ))}
          <Choice
            name="push-details"
            title="Show amounts and names"
            description="Anyone who sees this device can read them, also while it is locked."
            on={settings.showDetails}
            onChange={(next) => void change({ ...settings, showDetails: next }, () => turnOnPush(api, who, key, next))}
          />
        </>
      )}
      {guide && <InstallGuide open onOpenChange={setGuide} />}
    </div>
  );
}

function Choice({ name, title, description, on, onChange }: { name: string; title: string; description: string; on: boolean; onChange: (on: boolean) => void }) {
  return (
    <label className="flex cursor-pointer items-center gap-4 py-3.5">
      <span className="min-w-0 flex-1">
        <span className="block text-sm font-medium">{title}</span>
        <span className="text-muted-foreground block text-sm">{description}</span>
      </span>
      <Switch checked={on} onCheckedChange={onChange} data-testid={name} />
    </label>
  );
}

function explain(key: string | null, way: PushWay, on: boolean, audience: PushApi["audience"]): string {
  if (!key) return "Switched off in the shared demo, where everyone is signed in as the same person.";
  if (on) return "Amounts and names stay hidden unless you say otherwise below.";
  if (way === "install") return "An iPhone or iPad allows them once jwallet is on your home screen.";
  if (way === "blocked") return "This browser blocks them for jwallet. Allow notifications in its site settings, then come back.";
  if (way === "none") return "This browser cannot show them. Try the one that came with your phone.";
  return audience === "buyer" ? "Hear at once when someone pays you, asks you for money or refunds you." : "Hear at once when a customer pays.";
}
