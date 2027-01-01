"use client";

import { useEffect, useRef } from "react";
import { calm } from "@/lib/motion/calm";
import { cn } from "@/lib/utils";

const SWING = [0, 1, -0.7, 0.45, -0.25, 0.1, 0];

// The sign on a shop's door, made in 3D (design/paying/objects.py). It hangs from its nail and swings when somebody comes near,
// and turns over when the shop opens or closes. Decoration: the words beside it say the same.
export function DoorSign({ open, className }: { open: boolean; className?: string }) {
  const sign = useRef<HTMLSpanElement>(null);
  const was = useRef(open);

  const swing = (by: number, delay = 0) => {
    const here = sign.current;
    if (!here || calm() || here.getAnimations().length) return;
    here.animate(SWING.map((part) => ({ rotate: `${part * by}deg` })), { duration: 2200, delay, easing: "ease-in-out" });
  };

  useEffect(() => swing(-9, 350), []);
  useEffect(() => {
    if (was.current === open) return;
    was.current = open;
    swing(7);
  }, [open]);

  return (
    <span aria-hidden className={cn("block aspect-[688/586] select-none [perspective:60rem]", className)} onPointerEnter={(event) => swing(event.movementX < 0 ? -11 : 11)}>
      {/* The nail is the one point that stays where it is. */}
      <span ref={sign} className="relative block size-full origin-[50%_4%] [transform-style:preserve-3d]">
        <span className="ease-out-expo relative block size-full transition-transform duration-700 [transform-style:preserve-3d] motion-reduce:transition-none" style={{ transform: `rotateY(${open ? 0 : 180}deg)` }}>
          <Side file="sign-open" />
          <Side file="sign-closed" turned />
        </span>
      </span>
    </span>
  );
}

const Side = ({ file, turned = false }: { file: string; turned?: boolean }) => (
  // eslint-disable-next-line @next/next/no-img-element -- small, in its one size
  <img src={`/art/objects/${file}.webp`} width={688} height={586} alt="" draggable={false} decoding="async" className={cn("absolute inset-0 size-full drop-shadow-[0_10px_8px_#161a1733] [backface-visibility:hidden]", turned && "[transform:rotateY(180deg)]")} />
);
