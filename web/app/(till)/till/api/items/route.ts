import { answer, tillApi } from "@/lib/till/api";
import type { Till } from "@/lib/till/types";

// What the shop sells and what is left of it, for a till that has been open for a while.
export async function GET(request: Request): Promise<Response> {
  return answer(request, async (merchantId) => (await tillApi<Till>("", merchantId)).items);
}
