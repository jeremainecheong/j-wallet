"use client";

import { useCallback, useEffect, useState } from "react";
import type { Product } from "@/lib/products/types";
import { tillFetch } from "./browser";

const EVERY_MS = 20_000;

// The shop's items, asked for again now and then: a till stays open all day while others sell the same stock.
// Without a connection the last known ones stay.
export function useItems(shop: string, initial: Product[]): [items: Product[], refresh: () => void] {
  const [items, setItems] = useState(initial);
  const refresh = useCallback(() => {
    tillFetch<Product[]>(shop, "/items").then(setItems, () => {});
  }, [shop]);
  useEffect(() => {
    const look = () => document.visibilityState === "visible" && refresh();
    const timer = setInterval(look, EVERY_MS);
    document.addEventListener("visibilitychange", look);
    return () => {
      clearInterval(timer);
      document.removeEventListener("visibilitychange", look);
    };
  }, [refresh]);
  return [items, refresh];
}
