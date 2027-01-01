"use client";

import { useActionState } from "react";
import { toast } from "sonner";
import type { ActionResult } from "@/lib/actionResult";
import { sendForm } from "@/lib/reach";

type Action<T> = (previous: ActionResult<T>, form: FormData) => Promise<ActionResult<T>>;

// useActionState that says when it worked. The message is sent as the answer
// arrives, not from an effect: removing something also removes its row, and
// this hook with it, before an effect would run.
export function useToastAction<T extends object>(action: Action<T>, done: string | ((result: { ok: true } & T) => string)) {
  return useActionState<ActionResult<T>, FormData>(async (previous, form) => {
    const result = await sendForm(action, previous as ActionResult<T>, form);
    if (result?.ok) toast.success(typeof done === "string" ? done : done(result));
    return result;
  }, null);
}
