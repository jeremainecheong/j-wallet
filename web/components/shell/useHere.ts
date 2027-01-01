"use client";

import { usePathname } from "next/navigation";
import { useEffect, useOptimistic } from "react";
import { onSetOut } from "@/lib/going";

/** For a menu: the address somebody is at, and from the moment they set out for another one that one. */
export function useHere() {
  const [here, go] = useOptimistic(usePathname());
  useEffect(() => onSetOut(go), [go]);
  return here;
}
