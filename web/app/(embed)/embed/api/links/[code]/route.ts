import { paymentLink } from "@/lib/buyer/paymentLink";
import { formatMoney } from "@/lib/money";
import { errorLine } from "@/lib/serverLog";

// What a buy button on any website shows about the thing it sells: only what the link's own page says to anyone. Short-lived
// caches keep a busy shop's pages off our server and still say "Sold out" within the minute.
const OPEN_TO_ALL = { "access-control-allow-origin": "*", "cross-origin-resource-policy": "cross-origin" };
const FRESH = { ...OPEN_TO_ALL, "cache-control": "public, max-age=20, s-maxage=20, stale-while-revalidate=40" };

export async function GET(_request: Request, { params }: { params: Promise<{ code: string }> }): Promise<Response> {
  const { code } = await params;
  try {
    const link = await paymentLink(code);
    if (!link) return Response.json({ error: "not_found" }, { status: 404, headers: FRESH });
    return Response.json(
      {
        code: link.code,
        title: link.title,
        description: link.description,
        merchant: link.merchantName,
        price: link.amount ? formatMoney(link.amount) : "Pay what you like",
        amount: link.amount ? Number(link.amount.amountMinor) : null,
        currency: (link.amount ?? link.minimum)?.currency.toLowerCase() ?? null,
        availability: link.availability.toLowerCase(),
        remaining: link.remaining,
      },
      { headers: FRESH },
    );
  } catch (error) {
    console.error(errorLine("button_unavailable", error));
    return Response.json({ error: "unavailable" }, { status: 503, headers: { ...OPEN_TO_ALL, "cache-control": "no-store" } });
  }
}
