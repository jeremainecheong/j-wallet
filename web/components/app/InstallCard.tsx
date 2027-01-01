"use client";

import { useState, useSyncExternalStore } from "react";
import { lazily, SheetMissing } from "@/components/app/lazily";
import { ChevronRight, Phone } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { LogoMark } from "@/components/shell/Logo";
import { install, useInstallWay } from "@/lib/app/install";
import { isPutOff, putOff } from "@/lib/app/later";

const InstallGuide = lazily(() => import("./InstallGuide").then((m) => m.InstallGuide), { missing: SheetMissing });

const never = () => () => {};

// Offered on a phone, once there is something worth coming back for: the page decides when by rendering it. "Not now"
// keeps it away for two months; Account always has it.
export function InstallCard({ title, children }: { title: string; children: React.ReactNode }) {
  const way = useInstallWay();
  const handheld = useSyncExternalStore(never, () => window.matchMedia("(pointer: coarse)").matches, () => false);
  const waved = useSyncExternalStore(never, () => isPutOff("install"), () => true);
  const [closed, setClosed] = useState(false);
  const [guide, setGuide] = useState(false);
  if (closed || waved || !handheld || way === "installed" || way === "none") return null;
  const close = () => {
    putOff("install");
    setClosed(true);
  };
  return (
    <section aria-label="Add to home screen" className="bg-accent flex items-start gap-4 rounded-[1.25rem] p-5" data-testid="install-card">
      <LogoMark className="size-12 shrink-0" />
      <div className="min-w-0 flex-1">
        <h2 className="font-semibold">{title}</h2>
        <p className="text-muted-foreground mt-0.5 text-sm text-pretty">{children}</p>
        <div className="mt-3 flex flex-wrap gap-2">
          <Button
            size="sm"
            onClick={async () => {
              if (way === "ios") setGuide(true);
              else if (!(await install())) close();
            }}
          >
            Add to home screen
          </Button>
          <Button size="sm" variant="ghost" onClick={close}>
            Not now
          </Button>
        </div>
      </div>
      {guide && <InstallGuide open onOpenChange={setGuide} />}
    </section>
  );
}

// The same, as a row in Account. Nothing where it cannot be done or already is.
export function InstallRow() {
  const way = useInstallWay();
  const [guide, setGuide] = useState(false);
  if (way !== "prompt" && way !== "ios") return null;
  return (
    <>
      <button
        type="button"
        onClick={() => (way === "ios" ? setGuide(true) : void install())}
        className="surface pressable hover:bg-accent/40 focus-visible:ring-ring/50 flex min-h-14 w-full items-center gap-3 px-4 py-3 text-left text-sm outline-none focus-visible:ring-[3px]"
      >
        <Phone className="size-5 shrink-0" aria-hidden />
        <span className="flex-1 font-medium">Add jwallet to your home screen</span>
        <ChevronRight className="text-muted-foreground size-5 shrink-0" aria-hidden />
      </button>
      {guide && <InstallGuide open onOpenChange={setGuide} />}
    </>
  );
}
