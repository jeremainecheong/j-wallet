import { useEffect, useRef, type RefObject } from "react";

/**
 * On a phone the map is taller than the screen, so the page moves along with the payment.
 * It stops as soon as somebody scrolls by hand: then they are looking at something else.
 */
export function useFollow(map: RefObject<HTMLElement | null>, on: boolean, at: number) {
  const left = useRef(false);

  useEffect(() => {
    if (!on) return;
    left.current = false;
    const leave = () => {
      left.current = true;
    };
    window.addEventListener("wheel", leave, { passive: true });
    window.addEventListener("touchmove", leave, { passive: true });
    return () => {
      window.removeEventListener("wheel", leave);
      window.removeEventListener("touchmove", leave);
    };
  }, [on]);

  useEffect(() => {
    if (!on || at < 0 || left.current || !window.matchMedia("(max-width: 63.99rem)").matches) return;
    const tiles = map.current!.querySelectorAll<HTMLElement>(".lg\\:hidden [data-state=now]");
    const ys = [...tiles].map((tile) => tile.getBoundingClientRect()).map(({ top, bottom }) => (top + bottom) / 2);
    // The words lie over the lower half of the map. On a phone held sideways (`sideways:`) they stand beside it.
    const beside = window.matchMedia("(max-height: 32rem)").matches;
    if (ys.length > 0) window.scrollBy({ top: (Math.min(...ys) + Math.max(...ys)) / 2 - window.innerHeight * (beside ? 0.5 : 0.32), behavior: "smooth" });
  }, [map, on, at]);
}
