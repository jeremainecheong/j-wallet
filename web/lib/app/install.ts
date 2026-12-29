import { useSyncExternalStore } from "react";
import { isInstalled, isIos } from "./platform";

// Putting jwallet on a home screen. Chrome, Edge and Samsung Internet hand us a prompt to show when we choose. On an
// iPhone or iPad there is no prompt, only the Share menu, so we explain. Anywhere else there is nothing to offer.
type InstallPrompt = Event & { prompt: () => Promise<{ outcome: "accepted" | "dismissed" }> };

export type InstallWay = "installed" | "prompt" | "ios" | "none";

let prompt: InstallPrompt | null = null;
const listeners = new Set<() => void>();
const changed = () => listeners.forEach((listener) => listener());

if (typeof window !== "undefined") {
  window.addEventListener("beforeinstallprompt", (event) => {
    event.preventDefault(); // Ours comes at a better moment.
    prompt = event as InstallPrompt;
    changed();
  });
  window.addEventListener("appinstalled", () => {
    prompt = null;
    changed();
  });
}

function way(): InstallWay {
  if (isInstalled()) return "installed";
  if (prompt) return "prompt";
  return isIos() ? "ios" : "none";
}

function subscribe(listener: () => void) {
  listeners.add(listener);
  return () => listeners.delete(listener);
}

export const useInstallWay = () => useSyncExternalStore(subscribe, way, () => "none" as const);

// Shows the browser's own question. Each prompt works once; the browser sends another when it is ready to ask again.
export async function install(): Promise<boolean> {
  const asking = prompt;
  if (!asking) return false;
  prompt = null;
  const { outcome } = await asking.prompt();
  changed();
  return outcome === "accepted";
}
