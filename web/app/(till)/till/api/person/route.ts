import { answer, tillApi } from "@/lib/till/api";
import { setStaff } from "@/lib/till/place";
import type { Person } from "@/lib/till/types";

// Someone types their PIN; without one, whoever is at the till leaves it. What proves who they are stays in a cookie the page cannot read.
export async function POST(request: Request): Promise<Response> {
  return answer(request, async (merchantId) => {
    const { id, pin } = (await request.json()) as Record<string, unknown>;
    if (!pin) {
      await tillApi("/person", merchantId, { method: "DELETE" });
      await setStaff(null);
      return { person: null };
    }
    const { token, person } = await tillApi<{ token: string; person: Person }>("/person", merchantId, { method: "POST", body: { id, pin } });
    await setStaff(token);
    return { person };
  });
}
