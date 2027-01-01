"use client";

import { unstable_isUnrecognizedActionError, unstable_rethrow } from "next/navigation";
import { useActionState } from "react";

export type Unheard = { ok: false; error: string; retry?: boolean; unsure?: boolean };

// Asks the server for something. Without an answer a server action throws, and a form that lets it do that is replaced by the error
// page, and with it all that was typed. This answers the way an action does that failed: the form stays, and says so.
export async function reach<T>(ask: () => Promise<T>): Promise<T | Unheard> {
  try {
    return await ask();
  } catch (error) {
    unstable_rethrow(error); // on its way to another page, not a failure
    // The page is from before a release, and what it asks for has another name now. Nothing was done.
    if (unstable_isUnrecognizedActionError(error)) return { ok: false, error: "jwallet was updated while this page was open. Load the page again, then try once more." };
    // It was heard, and something broke there.
    if (error instanceof Error && "digest" in error) return { ok: false, error: "Something went wrong.", retry: true };
    return { ok: false, error: "We could not reach jwallet. Check your connection.", retry: true };
  }
}

const unclear = (answer: unknown): answer is Unheard => typeof answer === "object" && answer !== null && "retry" in answer && answer.retry === true;

/** Asks with a form. Only one that carries a key may be called safe to send again; for the others the answer is to look first. */
export async function sendForm<S>(action: (previous: S, form: FormData) => Promise<S>, previous: S, form: FormData): Promise<S | Unheard> {
  const answer = await reach(() => action(previous, form));
  const keyed = form.has("idempotencyKey") || form.has("key");
  return unclear(answer) && !keyed ? { ok: false, error: answer.error, unsure: true } : answer;
}

/** useActionState for what the server does, with a form that stays as it is when the server cannot be reached. */
export function useAction<S>(action: (previous: S, form: FormData) => Promise<S>) {
  type State = S | Unheard | null;
  const ask = (previous: Awaited<State>, form: FormData): Promise<State> => sendForm(action, previous as S, form);
  return useActionState<State, FormData>(ask, null as Awaited<State>);
}
