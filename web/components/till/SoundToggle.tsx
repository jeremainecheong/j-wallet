"use client";

import { Sound, SoundOff } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { chime, readySound, useSound } from "@/lib/till/chime";

export function SoundToggle() {
  const [on, setOn] = useSound();
  return (
    <Button
      variant="ghost"
      size="icon"
      aria-label="Sound when a payment arrives"
      aria-pressed={on}
      onClick={() => {
        setOn(!on);
        if (!on) {
          readySound();
          setTimeout(chime, 60);
        }
      }}
    >
      {on ? <Sound /> : <SoundOff />}
    </Button>
  );
}
