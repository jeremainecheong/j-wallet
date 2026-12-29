import { unstable_rethrow } from "next/navigation";
import { MerchantApiError, merchantApi, type List, type PayoutDetail, type PayoutTransaction } from "@/lib/merchant/api";
import { netOf, payoutCsv } from "@/lib/merchant/payouts";

const PAGE = 1000;

// Every line of a payout as a spreadsheet. It is read whole and checked
// against the payout first: a file cut short would look like missing money.
export async function GET(_request: Request, { params }: { params: Promise<{ id: string }> }): Promise<Response> {
  const { id } = await params;
  const path = `/v1/payouts/${encodeURIComponent(id)}`;
  try {
    const payout = await merchantApi<PayoutDetail>(path);
    const lines: PayoutTransaction[] = [];
    for (let more = true; more; ) {
      const after = lines.length ? `&starting_after=${lines[lines.length - 1].id}` : "";
      const page = await merchantApi<List<PayoutTransaction>>(`${path}/transactions?limit=${PAGE}${after}`);
      lines.push(...page.data);
      more = page.has_more && page.data.length > 0;
    }
    if (netOf(lines) !== BigInt(payout.amount)) {
      console.error(`payout ${payout.id}: its lines do not add up to it`);
      return sorry("This payout is still being checked. Try again later.", 503);
    }
    const day = payout.created ? new Date(payout.created * 1000).toISOString().slice(0, 10) : "";
    return new Response(payoutCsv(payout, lines), {
      headers: {
        "content-type": "text/csv; charset=utf-8",
        "content-disposition": `attachment; filename="payout-${day}-${payout.id.slice(0, 8)}.csv"`,
        "cache-control": "private, no-store",
      },
    });
  } catch (error) {
    unstable_rethrow(error);
    if (!(error instanceof MerchantApiError)) throw error;
    if (error.status === 401) return new Response(null, { status: 303, headers: { location: "/sign-in?ended=1" } });
    return error.status === 404 ? sorry("This business has no such payout.", 404) : sorry(error.message, error.status);
  }
}

const sorry = (message: string, status: number) => new Response(message, { status, headers: { "content-type": "text/plain; charset=utf-8" } });
