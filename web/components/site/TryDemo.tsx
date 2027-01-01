"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { startTransition, useState } from "react";
import { useEnter } from "@/components/demo/useEnter";
import { Loader2 } from "@/components/icons";
import { Button } from "@/components/ui/button";
import type { DemoRole, DemoStatus } from "@/lib/demo/config";

// One click from a public page to the inside of the demo. While its world is still being made, the click goes to /demo,
// which shows how far along it is.
export function TryDemo({ role, children, ...props }: { role: DemoRole; children: React.ReactNode } & React.ComponentProps<typeof Button>) {
  const router = useRouter();
  const { enter, entering } = useEnter();
  const [asking, setAsking] = useState(false);
  const busy = asking || entering !== null;

  async function open() {
    if (busy) return;
    setAsking(true);
    const ready = await demoReady();
    if (ready) await enter(role);
    startTransition(() => {
      if (!ready) router.push("/demo");
      setAsking(false);
    });
  }

  return (
    <Button asChild {...props}>
      <Link
        href="/demo"
        prefetch={false}
        aria-busy={busy}
        onClick={(event) => {
          // A new tab still goes to the front door.
          if (event.metaKey || event.ctrlKey || event.shiftKey) return;
          event.preventDefault();
          void open();
        }}
      >
        {children}
        {busy && <Loader2 className="animate-spin" />}
      </Link>
    </Button>
  );
}

async function demoReady(): Promise<boolean> {
  try {
    const response = await fetch("/demo/live", {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({ role: null, since: null }),
    });
    return response.ok && ((await response.json()) as DemoStatus).state === "ready";
  } catch {
    return false;
  }
}
