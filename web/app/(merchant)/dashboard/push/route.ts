import { ApiError, type EdgeRequest } from "@/lib/edge";
import { isSameOrigin } from "@/lib/sameOrigin";
import { teamApi } from "@/lib/team/api";

const MAX_BODY = 4_000;
const headers = { "cache-control": "no-store" };

// The browser's questions about its own notifications (lib/team/push.ts), passed on with the session from its cookie.
async function pass(request: Request, method: EdgeRequest["method"], path: string): Promise<Response> {
  if (!isSameOrigin(request.headers)) {
    return Response.json({ error: { message: "This request did not come from the dashboard." } }, { status: 403, headers });
  }
  try {
    const text = await request.text();
    const body = JSON.parse(text.length > MAX_BODY ? "{}" : text) as Record<string, unknown>;
    return Response.json({ data: (await teamApi(path, { method, body })) ?? {} }, { headers });
  } catch (error) {
    if (error instanceof SyntaxError) return Response.json({ error: { message: "That did not work. Try again." } }, { status: 400, headers });
    if (!(error instanceof ApiError)) throw error;
    return Response.json({ error: { message: error.message } }, { status: error.status, headers });
  }
}

export const POST = (request: Request) => pass(request, "POST", "/app/push/status");
export const PUT = (request: Request) => pass(request, "POST", "/app/push");
export const PATCH = (request: Request) => pass(request, "PATCH", "/app/push");
export const DELETE = (request: Request) => pass(request, "DELETE", "/app/push");
