"use client";

import { useRouter } from "next/navigation";
import { useState, useTransition } from "react";
import { TillError, tillFetch } from "@/lib/till/browser";

// Tells this device who or where it is, then shows the page again. busy lasts until the new page is there.
export function usePlace(shop: string) {
  const router = useRouter();
  const [problem, setProblem] = useState<string | null>(null);
  const [sending, setSending] = useState(false);
  const [loading, startLoading] = useTransition();

  const send = async (path: "/person" | "/register", body: object): Promise<boolean> => {
    setSending(true);
    setProblem(null);
    try {
      await tillFetch(shop, path, { method: "POST", body });
      startLoading(() => router.refresh());
      return true;
    } catch (error) {
      setProblem(error instanceof TillError ? error.message : "Something went wrong.");
      return false;
    } finally {
      setSending(false);
    }
  };
  return {
    busy: sending || loading,
    problem,
    forgetProblem: () => setProblem(null),
    signIn: (id: string, pin: string) => send("/person", { id, pin }),
    leave: () => send("/person", {}),
    choose: (id: string | null) => send("/register", { id }),
  };
}
