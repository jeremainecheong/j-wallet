"use client";

import { useEffect, useRef, useState } from "react";

// A sideways-scrolling box that the keyboard can reach, but only while there
// is something to scroll to, so ordinary tables add no extra stop.
export function ScrollBox({ label = "Scrolls sideways", ...props }: React.ComponentProps<"div"> & { label?: string }) {
  const box = useRef<HTMLDivElement>(null);
  const [scrolls, setScrolls] = useState(false);
  useEffect(() => {
    const element = box.current;
    if (!element) return;
    const measure = () => setScrolls(element.scrollWidth > element.clientWidth + 1);
    const observer = new ResizeObserver(measure);
    observer.observe(element);
    if (element.firstElementChild) observer.observe(element.firstElementChild);
    return () => observer.disconnect();
  }, []);
  return <div ref={box} {...(scrolls && { tabIndex: 0, role: "region", "aria-label": label })} {...props} />;
}
