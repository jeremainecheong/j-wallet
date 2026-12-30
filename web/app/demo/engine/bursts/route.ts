import { clientIp } from "@/lib/clientIp";
import type { HallWire } from "@/lib/demo/burst";
import { demoEnabled } from "@/lib/demo/config";
import { demoAnswer } from "@/lib/demo/server";
import { isSameOrigin } from "@/lib/sameOrigin";

// How the latest burst is going, or the rest of one the page already knows part of. Anybody may look.
export async function GET(request: Request): Promise<Response> {
  if (!demoEnabled) return new Response(null, { status: 404 });
  const asked = new URL(request.url).searchParams;
  const seen = new URLSearchParams();
  for (const name of ["id", "answers", "samples"]) {
    const value = asked.get(name);
    if (value && /^[A-Za-z0-9]{1,16}$/.test(value)) seen.set(name, value);
  }
  return passOn(() => demoAnswer<HallWire>(`/bursts?${seen}`, { method: "GET" }));
}

// Fires one. What may be fired, and how often, is for the demo service to say (ruby/demo's Bursts).
export async function POST(request: Request): Promise<Response> {
  if (!demoEnabled) return new Response(null, { status: 404 });
  if (!isSameOrigin(request.headers)) return new Response(null, { status: 403 });
  const asked = (await request.json().catch(() => null)) as { size?: unknown; trouble?: unknown } | null;
  const visitor = clientIp(request.headers.get("x-forwarded-for"));
  return passOn(() => demoAnswer("/bursts", { method: "POST", body: JSON.stringify({ size: asked?.size, trouble: asked?.trouble, visitor }) }));
}

async function passOn(ask: () => Promise<{ status: number; body: unknown }>): Promise<Response> {
  try {
    const { status, body } = await ask();
    return Response.json(body, { status, headers: { "cache-control": "no-store" } });
  } catch (error) {
    console.error(error);
    return Response.json({ error: "unavailable" }, { status: 503 });
  }
}
