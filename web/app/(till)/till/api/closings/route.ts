import { answer, tillApi } from "@/lib/till/api";
import type { Closing } from "@/lib/till/types";

// Ends the day at this till. The page makes up the id, so asking twice closes once.
export async function POST(request: Request): Promise<Response> {
  return answer(request, async (merchantId) => {
    const { id } = (await request.json()) as Record<string, unknown>;
    return tillApi<Closing>("/closings", merchantId, { method: "POST", body: { id } });
  });
}
