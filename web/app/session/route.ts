import { buyerApi } from "@/lib/buyer/api";
import { buyerSession, clearBuyerSession } from "@/lib/buyer/session";
import { isSameOrigin } from "@/lib/sameOrigin";

const SIGN_OUT = "mutation SignOut($input: SignOutInput!) { signOut(input: $input) { signedOut } }";

// Signs this browser out. The cookie goes whatever happens; ending the
// session at edge_api as well means a copy of the token is worth nothing.
// Its notifications stop too, even when the session had already run out.
export async function DELETE(request: Request): Promise<Response> {
  if (!isSameOrigin(request.headers)) return new Response(null, { status: 403 });
  const session = await buyerSession();
  const pushEndpoint = await pushAddress(request);
  if (session || pushEndpoint) {
    try {
      const body = JSON.stringify({ query: SIGN_OUT, variables: { input: { pushEndpoint } } });
      await buyerApi(body, { session, headers: request.headers });
    } catch (error) {
      console.error("sign-out did not reach the buyer API:", error);
    }
  }
  await clearBuyerSession();
  return new Response(null, { status: 204 });
}

async function pushAddress(request: Request): Promise<string | null> {
  try {
    const { pushEndpoint } = (await request.json()) as { pushEndpoint?: unknown };
    return typeof pushEndpoint === "string" && pushEndpoint.length <= 1024 ? pushEndpoint : null;
  } catch {
    return null;
  }
}
