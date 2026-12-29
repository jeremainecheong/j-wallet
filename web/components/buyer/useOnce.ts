import { useCallback, useRef } from "react";

// Runs one thing at a time and lets go of the rest. A second tap can arrive before the button is drawn disabled.
export function useOnce(): (run: () => Promise<unknown>) => void {
  const running = useRef(false);
  return useCallback((run) => {
    if (running.current) return;
    running.current = true;
    void run().finally(() => (running.current = false));
  }, []);
}
