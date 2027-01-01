import { calm } from "./calm";

// Paper bits for a card that is full or a sale that went through: thrown once from the middle of a box, gone within 1.5 seconds.
// The box has to be positioned. Nothing with reduced motion.
export function burst(box: HTMLElement | null, colours: readonly string[], { pieces = 18, x = 0.5, y = 0.5 } = {}) {
  if (!box || calm()) return;
  const { width, height } = box.getBoundingClientRect();
  for (let i = 0; i < pieces; i++) {
    const bit = document.createElement("span");
    const round = i % 3 === 0;
    const size = 6 + (i % 4) * 2;
    Object.assign(bit.style, {
      position: "absolute",
      left: `${x * 100}%`,
      top: `${y * 100}%`,
      width: `${size}px`,
      height: `${round ? size : size * 1.7}px`,
      borderRadius: round ? "50%" : "2px",
      background: colours[i % colours.length],
      pointerEvents: "none",
      zIndex: "5",
    });
    bit.setAttribute("aria-hidden", "true");
    box.append(bit);
    const angle = -Math.PI / 2 + (i / (pieces - 1) - 0.5) * Math.PI * 1.25;
    const far = (0.34 + ((i * 7) % 5) * 0.07) * Math.max(width, 260);
    const [dx, dy] = [Math.cos(angle) * far, Math.sin(angle) * far * 0.8];
    const spin = (i % 2 ? 1 : -1) * (160 + (i % 5) * 60);
    bit
      .animate(
        [
          { transform: "translate(-50%, -50%) scale(0.4)", opacity: 1 },
          { transform: `translate(calc(-50% + ${dx}px), calc(-50% + ${dy}px)) rotate(${spin * 0.6}deg)`, opacity: 1, offset: 0.4, easing: "cubic-bezier(0.4, 0, 0.9, 0.6)" },
          { transform: `translate(calc(-50% + ${dx * 1.15}px), calc(-50% + ${dy + height * 0.5 + 90}px)) rotate(${spin}deg)`, opacity: 0 },
        ],
        { duration: 1150 + (i % 5) * 70, easing: "cubic-bezier(0.16, 1, 0.3, 1)" },
      )
      .finished.finally(() => bit.remove());
  }
}
