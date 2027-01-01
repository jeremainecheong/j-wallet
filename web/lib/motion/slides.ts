// One page slides into the next for half a second, and a browser takes no press for anything that is part of the slide: the press
// goes to the bare page behind it, and nothing happens. So a press ends the slide at once, and goes to what lies there.

const PRESSED = "a[href], button, input, select, textarea, summary, label";
// A hand is not that still: this far is still the same place.
const STILL = 8;
const TRIES = 10;

const moving = () => document.getAnimations().filter(({ effect }) => effect instanceof KeyframeEffect && effect.pseudoElement?.startsWith("::view-transition"));
const frame = () => new Promise((next) => requestAnimationFrame(next));

function end(): boolean {
  const slides = moving();
  for (const slide of slides) slide.finish();
  return slides.length > 0;
}

export function pressThroughSlides(): () => void {
  let down: { x: number; y: number } | null = null;
  const pressed = ({ clientX: x, clientY: y }: PointerEvent) => {
    down = end() ? { x, y } : null;
  };
  const clicked = async ({ clientX: x, clientY: y, target }: MouseEvent) => {
    const from = down;
    down = null;
    if (!from || Math.hypot(x - from.x, y - from.y) > STILL) return;
    for (let tries = 0; end() && tries < TRIES; tries++) await frame();
    const there = document.elementFromPoint(x, y)?.closest<HTMLElement>(PRESSED);
    // Or it arrived by itself: for a finger, the browser looks again when it is lifted.
    if (!there || there.contains(target as Node)) return;
    there.focus({ preventScroll: true });
    there.click();
  };
  document.addEventListener("pointerdown", pressed, true);
  document.addEventListener("click", clicked, true);
  return () => {
    document.removeEventListener("pointerdown", pressed, true);
    document.removeEventListener("click", clicked, true);
  };
}
