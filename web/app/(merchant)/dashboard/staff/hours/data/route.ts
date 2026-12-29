import { ApiError } from "@/lib/edge";
import { hoursQuery, readHours } from "@/lib/merchant/readHours";

const headers = { "cache-control": "private, no-store" };

// The figures behind the page. Which days they cover depends on the reader's clock, so the page asks from the browser.
export async function GET(request: Request): Promise<Response> {
  const query = hoursQuery(request.url);
  if (!query) return Response.json({ error: "These days are not valid." }, { status: 400, headers });
  try {
    return Response.json(await readHours(query), { headers });
  } catch (error) {
    if (!(error instanceof ApiError)) throw error;
    return Response.json({ error: error.message }, { status: error.status, headers });
  }
}
