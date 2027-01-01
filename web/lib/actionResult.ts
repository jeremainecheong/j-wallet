import { unstable_rethrow } from "next/navigation";
import { ApiError } from "@/lib/edge";

// What a form's server action answers. retry: the outcome is unknown, so sending the same request again is worth doing, and safe
// with the same key. unsure: the outcome is unknown and there is no key (lib/reach sees to that).
export type ActionResult<T = object> = ({ ok: true } & T) | { ok: false; error: string; retry?: boolean; unsure?: boolean } | null;

// What the API says to developers, for a person.
const PLAINLY: Record<string, string> = {
  merchant_not_eligible: "Payments are paused on this account. The notice on your orders page says what is needed.",
  service_unavailable: "jwallet did not answer in time.",
  unreachable: "jwallet did not answer in time.",
  internal_error: "Something went wrong on our side.",
};

export function failure(error: unknown): { ok: false; error: string; retry?: boolean } {
  unstable_rethrow(error); // a redirect to sign in, not a failure
  if (error instanceof ApiError) {
    // 5xx and 409 contention: unknown outcome.
    const retry = error.status >= 500 || error.code === "contention";
    return { ok: false, error: PLAINLY[error.code] ?? error.message, retry };
  }
  console.error(error);
  return { ok: false, error: "Something went wrong." };
}

export const text = (form: FormData, name: string) => String(form.get(name) ?? "").trim();
