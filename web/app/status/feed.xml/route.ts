import { siteOrigin } from "@/lib/origin";
import { atom } from "@/lib/status";
import { readStatus } from "@/lib/statusServer";

// Incidents for news readers. Without an answer from jwallet there is no feed
// to give, and readers keep what they had.
export async function GET() {
  const page = `${await siteOrigin()}/status`;
  const { status } = await readStatus();
  if (!status?.components) return new Response("Try again in a minute.\n", { status: 503, headers: { "retry-after": "60" } });
  return new Response(atom(status, page), { headers: { "content-type": "application/atom+xml; charset=utf-8", "cache-control": "public, max-age=60" } });
}
