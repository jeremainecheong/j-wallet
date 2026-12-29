import { useState } from "react";
import { toast } from "sonner";
import { pushWay, turnOnPush, type PushApi, type PushSettings } from "@/lib/app/push";

// Turns notifications on, says how it went, and calls back: with the settings when it worked, with null when it did not.
export function useTurnOnPush(api: PushApi, who: string, done: (settings: PushSettings | null) => void) {
  const [busy, setBusy] = useState(false);
  async function turnOn(key: string) {
    setBusy(true);
    try {
      const settings = await turnOnPush(api, who, key, false);
      if (settings) toast.success("Notifications are on for this device");
      else if (pushWay() === "blocked") toast.message("Your browser will not ask again. You can allow them later in its settings.");
      done(settings);
    } catch (error) {
      // The browser's own words ("Registration failed - push service error") help nobody.
      const ours = error instanceof Error && !(error instanceof DOMException) && !(error instanceof TypeError);
      toast.error(ours ? error.message : "This browser could not turn them on. Check your connection and try again.");
      done(null);
    } finally {
      setBusy(false);
    }
  }
  return { busy, turnOn };
}
