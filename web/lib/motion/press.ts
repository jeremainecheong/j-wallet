import { calm } from "./calm";

/** The rubber stamp, a picture from design/paying/objects.py. */
export const STAMP_TOOL = { src: "/art/objects/stamp-tool.webp", width: 418, height: 638 };
/** When it touches the card, in milliseconds after it set off. */
export const HIT = 430;

// The stamp leaves its place, comes down on a place of the card, and goes back; the card gives a little. A tool that is out of
// sight where it stands (opacity 0) comes in only to do its work.
export function press(tool: HTMLElement | null, card: HTMLElement | null, slot: Element | null | undefined) {
  if (!tool || !card || !slot || calm()) return;
  tool.getAnimations().forEach((each) => each.cancel());
  const [from, to] = [tool.getBoundingClientRect(), slot.getBoundingClientRect()];
  if (!from.width || !to.width) return;
  // Its foot is as wide as the place it marks, and a little more.
  const size = (to.width * 1.3) / from.width;
  const x = to.left + to.width / 2 - (from.left + from.width / 2);
  const y = to.bottom + to.height * 0.12 - from.bottom;
  const over = (lift: number, turn: number, squash = 1) => `translate(${x}px, ${y - lift}px) rotate(${turn}deg) scale(${size}, ${size * squash})`;
  tool.animate(
    [
      { transform: "none", easing: "cubic-bezier(0.5, 0, 0.2, 1)" },
      { transform: over(to.height * 1.5, -9), offset: 0.3, opacity: 1, easing: "cubic-bezier(0.6, 0, 0.9, 0.4)" },
      { transform: over(0, 0, 0.95), offset: 0.43, opacity: 1 },
      { transform: over(0, 0), offset: 0.55, opacity: 1, easing: "cubic-bezier(0.3, 0, 0.2, 1)" },
      { transform: over(to.height * 1.4, 7), offset: 0.72, opacity: 1, easing: "cubic-bezier(0.5, 0, 0.1, 1)" },
      { transform: "none" },
    ],
    { duration: HIT / 0.43 },
  );
  card.animate([{ translate: "0 0" }, { translate: "0 4px" }, { translate: "0 0" }], { delay: HIT - 10, duration: 240, easing: "cubic-bezier(0.22, 1, 0.36, 1)" });
}
