"use client";

import { useEffect, useState } from "react";
import { Coin } from "@/components/brand/Coin";
import { cn } from "@/lib/utils";
import type { Metal } from "./metal";

const made = new Map<string, Promise<string | null>>();
let press: Promise<Metal | null> | null = null;
let plate: HTMLCanvasElement | null = null;

// One small press strikes every coin on the page, one after another, and keeps the pictures.
function strike(name: string, size: number, turn: number): Promise<string | null> {
  const key = `${name}/${size}/${turn}`;
  const known = made.get(key);
  if (known) return known;
  if (!press) {
    plate = document.createElement("canvas");
    press = Promise.all([import("./metal"), document.fonts.ready]).then(([{ metal }]) => metal(plate!, { name, detail: 1024, font: getComputedStyle(document.body).fontFamily }));
  }
  const picture = (async () => {
    const coin = await press;
    if (!coin) return null;
    coin.resize(size);
    coin.strike(name);
    coin.draw({ nod: 0.07, turn, scale: 0.96 });
    return plate!.toDataURL("image/webp", 0.9);
  })().catch(() => null);
  made.set(key, picture);
  return picture;
}

// A shop's struck coin, standing still, from about 64 px up (Coin is for less). size: pixels it is made with. The drawn one holds its place until it is ready, and stays where there is no WebGL.
export function StruckCoin({ name, size = 264, turn = -0.3, className }: { name: string; size?: number; turn?: number; className?: string }) {
  const [picture, setPicture] = useState<string | null>(null);
  useEffect(() => {
    let gone = false;
    void strike(name, size, turn).then((url) => gone || setPicture(url));
    return () => void (gone = true);
  }, [name, size, turn]);
  return (
    <span aria-hidden className={cn("relative grid shrink-0", className)}>
      {picture ? (
        // A picture made on this device: there is nothing for the image service to do.
        // eslint-disable-next-line @next/next/no-img-element
        <img src={picture} alt="" className="size-full" />
      ) : (
        <Coin name={name} finish="silver" className="size-[92%] place-self-center text-2xl" />
      )}
    </span>
  );
}
