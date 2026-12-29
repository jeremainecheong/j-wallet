import { buyerApi } from "@/lib/buyer/api";
import { deviceId } from "@/lib/buyer/device";
import { buyerSession, setBuyerSession } from "@/lib/buyer/session";
import { isSameOrigin } from "@/lib/sameOrigin";
import { errorLine } from "@/lib/serverLog";

const MAX_BODY = 100_000;

const refuse = (status: number, code: string, message: string) =>
  Response.json({ errors: [{ message, extensions: { code } }] }, { status, headers: { "cache-control": "no-store" } });

// The buyer API for our own pages: adds the session from its cookie, and
// keeps a new session in that cookie when a sign-in succeeds.
export async function POST(request: Request): Promise<Response> {
  if (!isSameOrigin(request.headers)) return refuse(403, "FORBIDDEN", "This request did not come from jwallet.");
  const body = await request.text();
  if (body.length > MAX_BODY) return refuse(413, "INVALID", "That request is too large.");

  let answer: Response;
  try {
    answer = await buyerApi(body, { session: await buyerSession(), headers: request.headers, device: await deviceId() });
  } catch (error) {
    console.error(errorLine("buyer_api_unreachable", error));
    return refuse(503, "RETRY", "jwallet is busy, please try again.");
  }
  const session = answer.headers.get("x-buyer-session");
  if (session) await setBuyerSession(session, Number(answer.headers.get("x-buyer-session-seconds")) || undefined);
  return new Response(answer.body, {
    status: answer.status,
    headers: { "content-type": answer.headers.get("content-type") ?? "application/json", "cache-control": "no-store" },
  });
}
