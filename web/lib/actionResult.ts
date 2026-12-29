import { unstable_rethrow } from "next/navigation";
import { ApiError } from "@/lib/edge";

// What a form's server action answers. retry: the outcome is unknown, so
// sending the same request again is safe and worth doing.
export type ActionResult<T = object> = ({ ok: true } & T) | { ok: false; error: string; retry?: boolean } | null;

export function failure(error: unknown): { ok: false; error: string; retry?: boolean } {
  unstable_rethrow(error); // a redirect to sign in, not a failure
  if (error instanceof ApiError) {
    // 5xx and 409 contention: unknown outcome, the same key is safe to retry.
    const retry = error.status >= 500 || error.code === "contention";
    // The API names the rule that refused it, for developers. A person needs to know where to look.
    const paused = error.code === "merchant_not_eligible";
    return { ok: false, error: paused ? "Payments are paused on this account. The notice on your orders page says what is needed." : error.message, retry };
  }
  console.error(error);
  return { ok: false, error: "Something went wrong." };
}

export const text = (form: FormData, name: string) => String(form.get(name) ?? "").trim();
