import type { QueueOrder } from "@/lib/store/types";
import { answer, tillApi } from "@/lib/till/api";

// Collected and cancelled orders, latest first, from after the one given.
export async function GET(request: Request): Promise<Response> {
  const after = new URL(request.url).searchParams.get("after");
  return answer(request, (merchantId) => tillApi<{ data: QueueOrder[]; has_more: boolean }>(`/orders/closed?limit=30${after ? `&starting_after=${encodeURIComponent(after)}` : ""}`, merchantId));
}
