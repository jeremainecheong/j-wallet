import { answer, tillApi } from "@/lib/till/api";

const MAX_BODY = 20_000;

// Rings up a sale. The till sends the same key again when it did not hear back.
export async function POST(request: Request): Promise<Response> {
  return answer(request, async (merchantId) => {
    const text = await request.text();
    const { lines, amount } = JSON.parse(text.length > MAX_BODY ? "{}" : text) as Record<string, unknown>;
    return tillApi("/sales", merchantId, {
      method: "POST",
      idempotencyKey: request.headers.get("idempotency-key") ?? undefined,
      body: { lines, amount },
    });
  });
}
