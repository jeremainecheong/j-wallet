import { connection } from "next/server";

// Where to report a weakness (RFC 9116). It must carry a date less than a year away.
export async function GET(request: Request) {
  await connection();
  const base = process.env.WEB_BASE_URL ?? new URL(request.url).origin;
  const expires = new Date(Date.now() + 180 * 86_400_000).toISOString();
  return new Response(`Contact: ${base}/help/contact\nExpires: ${expires}\nPolicy: ${base}/security\nPreferred-Languages: en\n`, {
    headers: { "content-type": "text/plain; charset=utf-8" },
  });
}
