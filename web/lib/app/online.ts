import { useSyncExternalStore } from "react";

function subscribe(onChange: () => void) {
  window.addEventListener("online", onChange);
  window.addEventListener("offline", onChange);
  return () => {
    window.removeEventListener("online", onChange);
    window.removeEventListener("offline", onChange);
  };
}

// "false" is certain. "true" only means there is some network, so a request may still fail.
export const useOnline = () => useSyncExternalStore(subscribe, () => navigator.onLine, () => true);
