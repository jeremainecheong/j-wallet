"use client";

import { useOptimistic, useTransition } from "react";
import { toast } from "sonner";
import { setTips } from "@/app/(till)/till/actions";
import { Switch } from "@/components/ui/switch";
import { reach } from "@/lib/reach";

export function TipsSwitch({ on }: { on: boolean }) {
  const [shown, show] = useOptimistic(on);
  const [saving, start] = useTransition();
  return (
    <Switch
      checked={shown}
      disabled={saving}
      aria-labelledby="tips-title"
      aria-describedby="tips-text"
      onCheckedChange={(tips) =>
        start(async () => {
          show(tips);
          const done = await reach(() => setTips(tips));
          if (done?.ok) toast.success(tips ? "Customers can add a tip" : "Tips are off");
          else toast.error(done?.error ?? "Something went wrong.");
        })
      }
    />
  );
}
