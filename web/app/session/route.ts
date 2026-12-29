import { buyerApi } from "@/lib/buyer/api";
import { buyerSession, clearBuyerSession } from "@/lib/buyer/session";
import { isSameOrigin } from "@/lib/sameOrigin";

// Signs this browser out. The cookie goes whatever happens; ending the
// session at edge_api as well means a copy of the token is worth nothing.
export async function DELETE(request: Request): Promise<Response> {
  if (!isSameOrigin(request.headers)) return new Response(null, { status: 403 });
  const session = await buyerSession();
  if (session) {
    try {
      const body = JSON.stringify({ query: "mutation { signOut(input: {}) { signedOut } }" });
      await buyerApi(body, { session, forwardedFor: request.headers.get("x-forwarded-for") });
    } catch (error) {
      console.error("sign-out did not reach the buyer API:", error);
    }
  }
  await clearBuyerSession();
  return new Response(null, { status: 204 });
}
