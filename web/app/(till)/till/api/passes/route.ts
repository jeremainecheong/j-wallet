import { answer, tillApi } from "@/lib/till/api";

export async function GET(request: Request): Promise<Response> {
  return answer(request, (merchantId) => tillApi("/passes", merchantId));
}
