import { clientIp } from "@/lib/clientIp";
import type { Chase } from "@/lib/demo/chase";
import { demoEnabled } from "@/lib/demo/config";
import { demoAnswer } from "@/lib/demo/server";
import { isSameOrigin } from "@/lib/sameOrigin";

const answer = (body: unknown, status: number) => Response.json(body, { status, headers: { "cache-control": "no-store" } });

async function pass<T>(path: string, request: RequestInit): Promise<Response> {
  try {
    const { status, body } = await demoAnswer<T>(path, request);
    return answer(body, status);
  } catch (error) {
    console.error(error);
    return answer({ error: "unavailable" }, 503);
  }
}

// How far one has come.
export async function GET(request: Request): Promise<Response> {
  if (!demoEnabled) return new Response(null, { status: 404 });
  const id = new URL(request.url).searchParams.get("id") ?? "";
  if (!/^[0-9a-f]{32}$/.test(id)) return answer({ error: "not found" }, 404);
  return pass<Chase>(`/chases/${id}`, { method: "GET" });
}

// Starts one. How many each visitor gets is for the demo service to say (ruby/demo's Chases).
export async function POST(request: Request): Promise<Response> {
  if (!demoEnabled) return new Response(null, { status: 404 });
  if (!isSameOrigin(request.headers)) return new Response(null, { status: 403 });
  return pass<{ id: string }>("/chases", { method: "POST", body: JSON.stringify({ visitor: clientIp(request.headers.get("x-forwarded-for")) }) });
}
