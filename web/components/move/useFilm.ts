"use client";

import { useCallback, useEffect, useRef, useState } from "react";

// How often the words and figures follow the picture.
const TELL_EVERY = 80;

// A film that plays from one moment to another. film is where it is on every frame, for what is drawn; shown follows a little less often.
export function useFilm(from: number, to: number) {
  const film = useRef(from);
  const [shown, setShown] = useState(from);
  const [playing, setPlaying] = useState(false);

  useEffect(() => {
    if (!playing) return;
    let frame = 0;
    let before = performance.now();
    let told = 0;
    const tick = (now: number) => {
      // A tab that was away goes on where it was.
      film.current = Math.min(to, film.current + Math.min(now - before, 100));
      before = now;
      if (now - told > TELL_EVERY || film.current === to) {
        told = now;
        setShown(film.current);
      }
      if (film.current === to) setPlaying(false);
      else frame = requestAnimationFrame(tick);
    };
    frame = requestAnimationFrame(tick);
    return () => cancelAnimationFrame(frame);
  }, [playing, to]);

  const seek = useCallback(
    (moment: number) => {
      film.current = Math.max(from, Math.min(to, moment));
      setShown(film.current);
    },
    [from, to],
  );
  return { film, shown, playing, setPlaying, seek, done: shown >= to };
}
