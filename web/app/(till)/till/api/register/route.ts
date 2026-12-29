import { answer } from "@/lib/till/api";
import { setRegister, setStaff } from "@/lib/till/place";

// Remembers which till this device is; without an id it has to be chosen again. jwallet checks the choice whenever it is used.
export async function POST(request: Request): Promise<Response> {
  return answer(request, async () => {
    const { id } = (await request.json()) as Record<string, unknown>;
    await setRegister(typeof id === "string" && /^[\w-]{1,64}$/.test(id) ? id : null);
    await setStaff(null);
    return { register: id ?? null };
  });
}
