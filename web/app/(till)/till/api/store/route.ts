import type { StoreSettings } from "@/lib/store/types";
import { answer, tillApi } from "@/lib/till/api";

// How busy the shop is: { pause: minutes } takes no new orders for a while, { prep: minutes } says how long one takes.
export async function POST(request: Request): Promise<Response> {
  return answer(request, async (merchantId) => {
    const { pause, prep } = (await request.json()) as { pause?: unknown; prep?: unknown };
    const { store } = await tillApi<{ store: StoreSettings }>(pause === undefined ? "/store/prep" : "/store/pause", merchantId, { method: "POST", body: { minutes: pause ?? prep } });
    return store;
  });
}
