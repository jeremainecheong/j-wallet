"use server";

import { revalidatePath } from "next/cache";
import { failure, text, type ActionResult } from "@/lib/actionResult";
import { merchantApi, MerchantApiError, type Payout } from "@/lib/merchant/api";
import { whyBlocked, whyNotInstant, type Schedule } from "@/lib/merchant/payOut";
import { parseMoney } from "@/lib/money";

const CHANGED: Record<string, string> = {
  balance_changed: "Your balance has just changed and no longer covers this. Check the amount and try again.",
  fee_changed: "The fee has changed. Check it and try again.",
  under_review: "We are checking this payout before it is sent. Your money is safe, and nothing is needed from you.",
  stopped_for_safety: "We could not send this payout. Contact support and we will look at it with you.",
  check_unavailable: "We could not check this payout just now. Nothing has moved. Try again in a few minutes.",
  instant_amount_too_large: "That is more than can go instantly right now. Send less, or choose standard.",
};

// Why core said no, in the shop's words. It looks again at everything the
// page showed, so the answer may be news.
function refusal(error: unknown) {
  if (!(error instanceof MerchantApiError) || error.status !== 409) return null;
  const known = ["not_eligible", "bank_changed", "in_progress", "nothing_to_pay", "bank_unknown", "bank_unsupported", "bank_new", "open_disputes", "daily_limit"];
  return CHANGED[error.code] ?? (known.includes(error.code) ? (whyBlocked(error.code) && whyNotInstant(error.code)) : null);
}

export async function payOut(_prev: ActionResult<{ payout: Payout }>, form: FormData): Promise<ActionResult<{ payout: Payout }>> {
  const currency = text(form, "currency").toUpperCase() || "USD";
  const amount = parseMoney(text(form, "amount"), currency);
  if (!amount) return { ok: false, error: "Enter an amount, like 25 or 25.50." };
  try {
    const payout = await merchantApi<Payout>("/app/payouts", {
      method: "POST",
      idempotencyKey: text(form, "idempotencyKey"),
      body: { amount: amount.amountMinor, currency, fee: text(form, "fee"), method: text(form, "method") },
    });
    revalidatePath("/dashboard/payouts");
    return { ok: true, payout };
  } catch (error) {
    const said = refusal(error);
    if (!said) return failure(error);
    revalidatePath("/dashboard/payouts");
    return { ok: false, error: said };
  }
}

export async function changeSchedule(_prev: ActionResult<{ schedule: Schedule }>, form: FormData): Promise<ActionResult<{ schedule: Schedule }>> {
  const frequency = text(form, "frequency");
  try {
    const schedule = await merchantApi<Schedule>("/app/payouts/schedule", {
      method: "POST",
      body: {
        frequency,
        ...(frequency === "weekly" ? { weekday: text(form, "weekday") } : {}),
        ...(frequency === "monthly" ? { day_of_month: text(form, "day_of_month") } : {}),
      },
    });
    revalidatePath("/dashboard/payouts");
    return { ok: true, schedule };
  } catch (error) {
    return failure(error);
  }
}
