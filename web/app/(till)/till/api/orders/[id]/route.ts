import type { QueueOrder } from "@/lib/store/types";
import { answer, tillApi } from "@/lib/till/api";

// Moves an order along with { stage }, or gives the money back with { cancel: true }.
export async function POST(request: Request, { params }: { params: Promise<{ id: string }> }): Promise<Response> {
  const { id } = await params;
  return answer(request, async (merchantId) => {
    const { stage, cancel } = (await request.json()) as { stage?: unknown; cancel?: unknown };
    return tillApi<QueueOrder>(`/orders/${encodeURIComponent(id)}/${cancel === true ? "cancel" : "stage"}`, merchantId, {
      method: "POST",
      idempotencyKey: request.headers.get("idempotency-key") ?? undefined,
      body: cancel === true ? {} : { stage },
    });
  });
}
