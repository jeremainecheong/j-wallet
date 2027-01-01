"use client";

import { useEffect } from "react";

// ?print=1 is where the PDF sends someone when our font cannot write a name on it: their own computer's fonts can.
export function PrintOnArrival() {
  useEffect(() => {
    if (!new URLSearchParams(window.location.search).has("print")) return;
    window.history.replaceState(null, "", window.location.pathname); // once, and not again after a reload
    window.print();
  }, []);
  return null;
}
