import { customerDocument, customerInvoice } from "@/lib/buyer/invoice";
import { invoicePdf, pdfResponse, printable } from "@/lib/invoices/pdf";
import { siteOrigin } from "@/lib/origin";

export async function GET(_request: Request, { params }: { params: Promise<{ code: string }> }): Promise<Response> {
  const { code } = await params;
  const invoice = await customerInvoice(code);
  if (!invoice) return new Response("There is nothing at this address.", { status: 404, headers: { "content-type": "text/plain; charset=utf-8" } });
  const paper = customerDocument(invoice, await siteOrigin());
  // Our font lacks some scripts. The page prints them with the reader's own.
  if (!printable(paper)) return new Response(null, { status: 303, headers: { location: `/i/${invoice.code}?print=1` } });
  return pdfResponse(await invoicePdf(paper), paper);
}
