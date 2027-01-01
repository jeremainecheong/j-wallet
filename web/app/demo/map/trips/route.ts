import { clientIp } from "@/lib/clientIp";
import { demoEnabled } from "@/lib/demo/config";
import { demoAnswer } from "@/lib/demo/server";
import { setOff, type Ticket } from "@/lib/demo/setOff";
import { WAYS, type TripWire } from "@/lib/demo/trip";
import { isSameOrigin } from "@/lib/sameOrigin";

const answer = (body: unknown, status: number) => Response.json(body, { status, headers: { "cache-control": "no-store" } });

// How far a payment has come, or without an id the latest one that arrived everywhere. Anybody may look.
export async function GET(request: Request): Promise<Response> {
  if (!demoEnabled) return new Response(null, { status: 404 });
  const id = new URL(request.url).searchParams.get("id");
  if (id !== null && !/^[0-9a-f]{32}$/.test(id)) return answer({ error: "not found" }, 404);
  try {
    const { status, body } = await demoAnswer<TripWire>(id ? `/trips?id=${id}` : "/trips", { method: "GET" });
    // Nobody has sent one yet, or the demo is still being filled. That is no fault, so the browser does not note one.
    if (id === null && (status === 404 || status === 409)) return answer(null, 200);
    return answer(body, status);
  } catch (error) {
    console.error(error);
    return answer({ error: "unavailable" }, 503);
  }
}

// Sends one off. How many each visitor gets is for the demo service to say (ruby/demo's Trips).
export async function POST(request: Request): Promise<Response> {
  if (!demoEnabled) return new Response(null, { status: 404 });
  if (!isSameOrigin(request.headers)) return new Response(null, { status: 403 });
  const { way } = ((await request.json().catch(() => null)) ?? {}) as { way?: unknown };
  const chosen = WAYS.find((one) => one === way);
  if (!chosen) return answer({ error: "no such way to pay" }, 400);
  const visitor = clientIp(request.headers.get("x-forwarded-for"));
  try {
    const { status, body } = await demoAnswer<Ticket>("/trips", { method: "POST", body: JSON.stringify({ way: chosen, visitor }) });
    if (status !== 201) return answer(body, status);
    if (!(await setOff(body, chosen, request.headers))) return answer({ error: "refused" }, 502);
    return answer({ id: body.id }, 201);
  } catch (error) {
    console.error(error);
    return answer({ error: "unavailable" }, 503);
  }
}
