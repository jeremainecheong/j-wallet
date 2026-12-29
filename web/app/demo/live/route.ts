import type { DemoLive } from "@/lib/demo/config";
import { demoEnabled, DEMO_ROLES } from "@/lib/demo/config";
import { demoPost } from "@/lib/demo/server";
import { isSameOrigin } from "@/lib/sameOrigin";

// How the demo world is doing and what just happened in it. Asking also keeps it moving: it rests when nobody looks.
export async function POST(request: Request): Promise<Response> {
  if (!demoEnabled) return new Response(null, { status: 404 });
  if (!isSameOrigin(request.headers)) return new Response(null, { status: 403 });

  const asked = (await request.json().catch(() => null)) as { role?: unknown; since?: unknown } | null;
  const role = DEMO_ROLES.find((r) => r === asked?.role) ?? null;
  const since = Number.isSafeInteger(asked?.since) ? asked?.since : null;
  try {
    return Response.json(await demoPost<DemoLive>("/watch", { role, since }));
  } catch (error) {
    console.error(error);
    return Response.json({ error: "unavailable" }, { status: 503 });
  }
}
