import type { Queue } from "@/lib/store/types";
import { answer, tillApi } from "@/lib/till/api";

// What was ordered online and still has to be made or handed over.
export async function GET(request: Request): Promise<Response> {
  return answer(request, (merchantId) => tillApi<Queue>("/orders", merchantId));
}
