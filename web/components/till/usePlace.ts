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

  // What the server answered, or null when it did not work.
  const ask = async <T,>(path: "/person" | "/register" | "/clock", body: object): Promise<T | null> => {
    setSending(true);
    setProblem(null);
    try {
      const answer = await tillFetch<T>(shop, path, { method: "POST", body });
      startLoading(() => router.refresh());
      return answer;
    } catch (error) {
      setProblem(error instanceof TillError ? error.message : "Something went wrong.");
      return null;
    } finally {
      setSending(false);
    }
  };
  const send = async (...sent: Parameters<typeof ask>) => (await ask(...sent)) !== null;
  return {
    busy: sending || loading,
    problem,
    forgetProblem: () => setProblem(null),
    signIn: (id: string, pin: string) => send("/person", { id, pin }),
    leave: () => send("/person", {}),
    clockIn: () => send("/clock", { working: true }),
    // Ends their work and hands the till over.
    clockOut: () => ask<{ started: number | null; ended: number | null }>("/clock", { working: false }),
    choose: (id: string | null) => send("/register", { id }),
  };
}
