"use client";

import { useSyncExternalStore } from "react";
import { store, stored } from "./store";

// Two short rising notes, so staff hear that a payment arrived without looking. Drawn by the browser: no file to load.
const NAME = "jwallet.till.sound";
const listeners = new Set<() => void>();
let context: AudioContext | undefined;

const isOn = () => stored(NAME) !== "off";

export function useSound(): [boolean, (on: boolean) => void] {
  const on = useSyncExternalStore(
    (listener) => {
      listeners.add(listener);
      return () => void listeners.delete(listener);
    },
    isOn,
    () => true,
  );
  return [
    on,
    (next) => {
      store(NAME, next ? "on" : "off");
      listeners.forEach((listener) => listener());
    },
  ];
}

// Browsers only allow sound after a tap, so the tap on Charge gets it ready.
export function readySound(): void {
  if (!isOn() || typeof AudioContext === "undefined") return;
  context ??= new AudioContext();
  void context.resume().catch(() => {});
}

export function chime(): void {
  if (!isOn() || context?.state !== "running") return;
  const { currentTime, destination } = context;
  [880, 1318.5].forEach((pitch, i) => {
    const at = currentTime + i * 0.11;
    const note = context!.createOscillator();
    const volume = context!.createGain();
    note.frequency.value = pitch;
    volume.gain.setValueAtTime(0.0001, at);
    volume.gain.exponentialRampToValueAtTime(0.18, at + 0.015);
    volume.gain.exponentialRampToValueAtTime(0.0001, at + 0.32);
    note.connect(volume).connect(destination);
    note.start(at);
    note.stop(at + 0.34);
  });
}
