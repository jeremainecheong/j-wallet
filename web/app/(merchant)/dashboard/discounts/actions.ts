"use server";

import { revalidatePath } from "next/cache";
import { failure, text, type ActionResult } from "@/lib/actionResult";
import { CODE, tidyCode, type Discount } from "@/lib/merchant/discounts";
import { parseMoney } from "@/lib/money";
import { currentTeam, teamApi } from "@/lib/team/api";

type Changed = ActionResult<{ discount: Discount }>;

async function send(path: string, body?: Record<string, unknown>, idempotencyKey?: string): Promise<Changed> {
  try {
    const { organisation, merchantId } = await currentTeam();
    const discount = await teamApi<Discount>(`/app/organisations/${organisation.id}/discounts${path}?merchant_id=${merchantId}`, { method: "POST", body, idempotencyKey });
    revalidatePath("/dashboard/discounts");
    return { ok: true, discount };
  } catch (error) {
    return failure(error);
  }
}

const refuse = (error: string): Changed => ({ ok: false, error });

export async function createDiscount(_previous: Changed, form: FormData): Promise<Changed> {
  const currency = text(form, "currency") || "USD";
  const code = tidyCode(text(form, "code"));
  if (!CODE.test(code)) return refuse("A code is 3 to 20 letters, numbers or dashes, like SPRING20.");
  const percent = text(form, "kind") === "percent";
  const off = Number(text(form, "percent"));
  if (percent && !(off >= 1 && off <= 90)) return refuse("Take off between 1% and 90%.");
  const amount = percent ? null : parseMoney(text(form, "amount"), currency);
  if (!percent && !amount) return refuse("Enter what the code takes off, like 5 or 5.50.");
  const least = text(form, "min_spend");
  const minSpend = least ? parseMoney(least, currency) : null;
  if (least && !minSpend) return refuse("Enter the smallest order as an amount, like 20, or leave it empty.");
  const uses = text(form, "max_uses");
  if (uses && !/^[1-9]\d{0,5}$/.test(uses)) return refuse("Enter how many times it can be used, like 100, or leave it empty.");
  return send(
    "",
    {
      code,
      kind: percent ? "percent" : "amount",
      currency,
      ...(percent ? { percent_bps: Math.round(off * 100) } : { amount: amount?.amountMinor }),
      ...(minSpend ? { min_spend: minSpend.amountMinor } : {}),
      ...(uses ? { max_uses: uses } : {}),
      once_per_customer: text(form, "once_per_customer") === "on",
      expires_at: text(form, "expires_at"),
    },
    text(form, "idempotencyKey"),
  );
}

export async function stopDiscount(_previous: Changed, form: FormData): Promise<Changed> {
  return send(`/${encodeURIComponent(text(form, "id"))}/stop`);
}
