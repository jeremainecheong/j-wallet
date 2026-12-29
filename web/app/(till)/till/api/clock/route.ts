import { answer, tillApi } from "@/lib/till/api";
import { setStaff } from "@/lib/till/place";

// Whoever is at the till starts or ends work. Someone who goes home also leaves the till.
export async function POST(request: Request): Promise<Response> {
  return answer(request, async (merchantId) => {
    const { working } = (await request.json()) as Record<string, unknown>;
    const shift = await tillApi<{ started: number | null; ended: number | null }>("/clock", merchantId, { method: "POST", body: { working: working === true } });
    if (working !== true) {
      await tillApi("/person", merchantId, { method: "DELETE" });
      await setStaff(null);
    }
    return shift;
  });
}
