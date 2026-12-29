"use client";

import { useRef } from "react";

// A surface that leans toward the pointer while light slides across it (see .tilt in globals.css). Writes CSS variables
// straight to the element, so moving the pointer never re-renders React. Still under reduced motion.
export function Tilt({ className, children, ...props }: React.ComponentProps<"div">) {
  const ref = useRef<HTMLDivElement>(null);
  const frame = useRef(0);
  const move = (event: React.PointerEvent) => {
    const el = ref.current;
    if (!el) return;
    const { clientX, clientY } = event;
    cancelAnimationFrame(frame.current);
    frame.current = requestAnimationFrame(() => {
      const box = el.getBoundingClientRect();
      const x = Math.min(1, Math.max(0, (clientX - box.left) / box.width));
      const y = Math.min(1, Math.max(0, (clientY - box.top) / box.height));
      el.style.setProperty("--tx", String(x));
      el.style.setProperty("--ty", String(y));
      el.dataset.lit = "";
    });
  };
  const rest = () => {
    cancelAnimationFrame(frame.current);
    const el = ref.current;
    if (!el) return;
    el.style.removeProperty("--tx");
    el.style.removeProperty("--ty");
    delete el.dataset.lit;
  };
  return (
    <div ref={ref} className="tilt" onPointerMove={move} onPointerLeave={rest} onPointerCancel={rest} {...props}>
      <div className={className}>{children}</div>
    </div>
  );
}
