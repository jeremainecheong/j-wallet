"use server";

import { revalidatePath } from "next/cache";
import { failure, text, type ActionResult } from "@/lib/actionResult";
import { packProblem, packTerms, problemWith, type Deal } from "@/lib/merchant/deals";
import { parseMoney } from "@/lib/money";
import { currentTeam, teamApi } from "@/lib/team/api";

type Changed = ActionResult<{ deal: Deal }>;

async function send(path: string, body?: Record<string, unknown>, idempotencyKey?: string): Promise<Changed> {
  try {
    const { organisation, merchantId } = await currentTeam();
    const deal = await teamApi<Deal>(`/app/organisations/${organisation.id}/deals${path}?merchant_id=${merchantId}`, { method: "POST", body, idempotencyKey });
    revalidatePath("/dashboard/deals");
    return { ok: true, deal };
  } catch (error) {
    return failure(error);
  }
}

export async function createDeal(_previous: Changed, form: FormData): Promise<Changed> {
  const currency = text(form, "currency") || "USD";
  const minor = (name: string) => Number(parseMoney(text(form, name), currency)?.amountMinor ?? 0);
  if (text(form, "kind") === "item") {
    const item = { name: text(form, "item"), pieces: Number(text(form, "pieces")), paid_pieces: Number(text(form, "paid_pieces")) };
    const one = minor("one");
    const wrong = packProblem(item, one, currency);
    if (wrong) return { ok: false, error: wrong };
    return send("", { ...packTerms({ currency, one, ...item }), item: item.name, pieces: item.pieces, paid_pieces: item.paid_pieces }, text(form, "idempotencyKey"));
  }
  const terms = { currency, price: minor("price"), value: minor("value") };
  const error = problemWith(terms);
  if (error) return { ok: false, error };
  return send("", terms, text(form, "idempotencyKey"));
}

export async function stopDeal(_previous: Changed, form: FormData): Promise<Changed> {
  return send(`/${encodeURIComponent(text(form, "id"))}/stop`);
}
