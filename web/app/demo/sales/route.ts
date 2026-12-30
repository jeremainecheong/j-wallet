import { clientIp } from "@/lib/clientIp";
import { demoEnabled } from "@/lib/demo/config";
import { demoAnswer } from "@/lib/demo/server";
import { isSameOrigin } from "@/lib/sameOrigin";

// An unpaid order at the demo's shop, for a visitor to pay and then follow. How many each gets is for the demo service
// to say (ruby/demo's Follow).
export async function POST(request: Request): Promise<Response> {
  if (!demoEnabled) return new Response(null, { status: 404 });
  if (!isSameOrigin(request.headers)) return new Response(null, { status: 403 });
  const visitor = clientIp(request.headers.get("x-forwarded-for"));
  try {
    const { status, body } = await demoAnswer("/sales", { method: "POST", body: JSON.stringify({ visitor }) });
    return Response.json(body, { status });
  } catch (error) {
    console.error(error);
    return Response.json({ error: "unavailable" }, { status: 503 });
  }
}
