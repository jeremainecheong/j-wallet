import { useEffect } from "react";

// Tells the page whether what pays is on the screen and can be charged, so that its button waits until then. Nobody pays with
// a card they have not seen. onReady must stay the same function, like a state setter.
export function useReady(ready: boolean, onReady?: (ready: boolean) => void) {
  useEffect(() => {
    onReady?.(ready);
    return () => onReady?.(false);
  }, [ready, onReady]);
}
