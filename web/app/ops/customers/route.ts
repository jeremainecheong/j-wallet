import { OpsRefusal, OpsSignInRequired, opsRest } from "@/lib/ops/client";
import type { CustomerSearchResult } from "@/lib/ops/customers";
import { isSameOrigin } from "@/lib/sameOrigin";
import { errorLine } from "@/lib/serverLog";

const answer = (body: unknown, status = 200) => Response.json(body, { status, headers: { "cache-control": "no-store" } });
const refuse = (status: number, message: string) => answer({ error: { message } }, status);

// Finds customers for the console's own pages, adding the operator's session
// from its cookie. Core checks the session and records the search.
export async function POST(request: Request): Promise<Response> {
  if (!isSameOrigin(request.headers)) return refuse(403, "This request did not come from jwallet.");
  const text = (await request.json().catch(() => null))?.text;
  if (typeof text !== "string" || text.length > 1_000) return refuse(422, "Type a name, an address or a number.");

  try {
    return answer(await opsRest<CustomerSearchResult>("/ops/customers/search", { method: "POST", body: { text } }));
  } catch (error) {
    if (error instanceof OpsSignInRequired) return refuse(401, error.message);
    if (error instanceof OpsRefusal) return refuse(error.status, error.message);
    console.error(errorLine("customer_search_failed", error));
    return refuse(503, "We could not search just now. Try again.");
  }
}
