import { unstable_rethrow } from "next/navigation";
import { invoicePdf, pdfResponse, printable } from "@/lib/invoices/pdf";
import { MerchantApiError, merchantApi } from "@/lib/merchant/api";
import { shopDocument, type Invoice } from "@/lib/merchant/invoices";
import { invoicingShop } from "@/lib/merchant/invoicing";
import { siteOrigin } from "@/lib/origin";

// The shop's own copy. Opening the customer's would count as the customer having seen it.
export async function GET(_request: Request, { params }: { params: Promise<{ id: string }> }): Promise<Response> {
  const { id } = await params;
  try {
    const [invoice, { shop }, origin] = await Promise.all([merchantApi<Invoice>(`/v1/invoices/${encodeURIComponent(id)}`), invoicingShop(), siteOrigin()]);
    const paper = shopDocument(invoice, shop, origin);
    if (!printable(paper)) return new Response(null, { status: 303, headers: { location: `/dashboard/invoices/${invoice.id}?print=1` } });
    return pdfResponse(await invoicePdf(paper), paper);
  } catch (error) {
    unstable_rethrow(error);
    if (!(error instanceof MerchantApiError)) throw error;
    if (error.status === 401) return new Response(null, { status: 303, headers: { location: "/sign-in?ended=1" } });
    return new Response(error.status === 404 ? "This business has no such invoice." : error.message, { status: error.status, headers: { "content-type": "text/plain; charset=utf-8" } });
  }
}
