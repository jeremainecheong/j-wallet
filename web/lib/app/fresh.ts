import { useEffect } from "react";

const RESTED_MS = 15_000;

// Calls refresh when someone comes back to the app after a while, or back online: a phone keeps an app as it was left,
// so what it shows may be hours old.
export function useFreshOnReturn(refresh: () => void) {
  useEffect(() => {
    let left = Date.now();
    const look = () => {
      if (document.hidden) left = Date.now();
      else if (Date.now() - left > RESTED_MS) refresh();
    };
    document.addEventListener("visibilitychange", look);
    window.addEventListener("online", refresh);
    return () => {
      document.removeEventListener("visibilitychange", look);
      window.removeEventListener("online", refresh);
    };
  }, [refresh]);
}
