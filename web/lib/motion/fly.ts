import { calm } from "./calm";

export type Flight = { src: string; from: DOMRect };

/** Where a picture is now, to send it off once what it flies to is on the page. */
export function flightFrom(picture: HTMLImageElement | null | undefined): Flight | null {
  const from = picture?.getBoundingClientRect();
  return picture?.currentSrc && from?.width ? { src: picture.currentSrc, from } : null;
}

// Something that was chosen flies into the bag: up a little, over, and down into it, and the bag gives under it.
export function fly({ src, from }: Flight, bag: HTMLElement | null) {
  if (!bag || calm()) return;
  const to = bag.getBoundingClientRect();
  if (!to.width) return;
  // A square from the middle of the picture, never larger than a hand.
  const side = Math.min(from.width, from.height, 260);
  const thing = document.createElement("img");
  thing.src = src;
  thing.alt = "";
  Object.assign(thing.style, {
    position: "fixed",
    left: `${from.left + from.width / 2 - side / 2}px`,
    top: `${from.top + from.height / 2 - side / 2}px`,
    width: `${side}px`,
    height: `${side}px`,
    objectFit: "cover",
    borderRadius: "18%",
    boxShadow: "0 24px 40px -18px #161a1766",
    pointerEvents: "none",
    zIndex: "60",
  });
  document.body.append(thing);
  const dx = to.left + to.width / 2 - (from.left + from.width / 2);
  const dy = to.top + to.height * 0.3 - (from.top + from.height / 2);
  const small = (to.width * 0.5) / side;
  const over = Math.min(dy, 0) - Math.min(120, innerHeight * 0.14);
  const time = 640;
  thing
    .animate(
      [
        { transform: "none", easing: "cubic-bezier(0.3, 0.5, 0.5, 1)" },
        { transform: `translate(${dx * 0.62}px, ${over}px) rotate(${dx < 0 ? -8 : 8}deg) scale(${small * 1.5})`, offset: 0.52, easing: "cubic-bezier(0.5, 0, 0.9, 0.6)" },
        { transform: `translate(${dx}px, ${dy}px) rotate(0deg) scale(${small * 0.7})`, opacity: 1, offset: 0.96 },
        { transform: `translate(${dx}px, ${dy + 10}px) scale(${small * 0.6})`, opacity: 0 },
      ],
      { duration: time },
    )
    .finished.finally(() => thing.remove());
  bag.animate([{ transform: "none" }, { transform: "scale(1.1, 0.88)" }, { transform: "scale(0.96, 1.07) translateY(-4%)" }, { transform: "none" }], { duration: 420, delay: time * 0.92, easing: "ease-out" });
}
