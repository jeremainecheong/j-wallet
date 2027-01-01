import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { InvoicePaper } from "@/components/invoices/InvoicePaper";
import { PrintOnArrival } from "@/components/invoices/PrintOnArrival";
import { Download } from "@/components/icons";
import { BuyerShell } from "@/components/shell/BuyerShell";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import type { CustomerInvoice } from "@/graphql/invoices";
import { customerDocument, customerInvoice } from "@/lib/buyer/invoice";
import { dayText, documentTitle } from "@/lib/invoices/document";
import { formatMoney } from "@/lib/money";
import { siteOrigin } from "@/lib/origin";
import { StatusCard } from "../../checkout/[orderId]/parts";
import { AnswerQuote } from "./AnswerQuote";
import { PayInvoice } from "./PayInvoice";
import { Panel } from "./Panel";
import { PrintButton } from "./PrintButton";

type Params = Promise<{ code: string }>;

// Only that it is an invoice: a chat app keeps what it shows, and the amount and the name are the customer's own business.
export const metadata: Metadata = { title: "Invoice", robots: { index: false } };

export default function InvoicePage({ params }: { params: Params }) {
  return (
    <BuyerShell desk>
      <Suspense fallback={<Skeleton className="h-[40rem] rounded-[0.5rem] lg:w-2/3" aria-label="Loading" />}>
        <Sent params={params} />
      </Suspense>
    </BuyerShell>
  );
}

async function Sent({ params }: { params: Params }) {
  const [invoice, origin] = await Promise.all([params.then(({ code }) => customerInvoice(code)), siteOrigin()]);
  if (!invoice) {
    return (
      <div className="mx-auto max-w-md">
        <StatusCard art="envelope" title="Nothing here">
          Check the address, or ask the shop to send it again.
        </StatusCard>
      </div>
    );
  }
  const paper = customerDocument(invoice, origin);
  return (
    <div className="grid items-start gap-x-14 gap-y-10 pt-2 md:pt-6 lg:grid-cols-[minmax(0,1fr)_22rem] print:block">
      <aside className="lg:sticky lg:top-20 lg:order-2 print:hidden">
        <NextStep invoice={invoice} />
      </aside>
      <div className="min-w-0 space-y-4">
        <InvoicePaper invoice={paper} heading={false} className="rounded-[0.5rem] shadow-none print:rounded-none print:p-0 print:ring-0" />
        <div className="flex flex-wrap gap-2 print:hidden">
          <Button asChild variant="outline" size="lg">
            <a href={`/i/${invoice.code}/pdf`} target="_blank" rel="noopener">
              <Download /> Download PDF
            </a>
          </Button>
          <PrintButton />
          <PrintOnArrival />
        </div>
      </div>
    </div>
  );
}

// What there is to do now, in one panel.
function NextStep({ invoice }: { invoice: CustomerInvoice }) {
  const shop = invoice.merchantName;
  const title = documentTitle(invoice);
  switch (invoice.status) {
    case "CANCELLED":
      return <Panel title={title} headline="Cancelled" lead={`${shop} cancelled this ${invoice.quote ? "quote" : "invoice"}. There is nothing to pay.`} />;
    case "DECLINED":
      return <Panel title={title} headline="You declined" lead={`${shop} has been told. Changed your mind? Ask them for a new quote.`} />;
    case "EXPIRED":
      return <Panel title={title} headline="No longer open" lead={`This quote was open until ${dayText(invoice.dueOn)}. Ask ${shop} for a new one.`} />;
    case "ACCEPTED":
      return (
        <Panel title={title} headline="Accepted" lead={`${invoice.answeredBy ? `${invoice.answeredBy} accepted this quote.` : "This quote was accepted."} The invoice is ready.`}>
          {invoice.invoiceCode && (
            <Button asChild size="xl" className="w-full">
              <Link href={`/i/${invoice.invoiceCode}`}>Go to the invoice</Link>
            </Button>
          )}
        </Panel>
      );
    case "PAID":
      return (
        <Panel
          title={title}
          headline="Paid"
          lead={BigInt(invoice.refunded.amountMinor) > BigInt(0) ? `${shop} refunded ${formatMoney(invoice.refunded)} of it.` : `Nothing is left to pay. Thank you from ${shop}.`}
        />
      );
    default:
      if (!invoice.quote) return <PayInvoice invoice={invoice} />;
      return <AnswerQuote code={invoice.code} shop={shop} title={title} total={formatMoney(invoice.total)} until={dayText(invoice.dueOn)} deposit={invoice.deposit && formatMoney(invoice.deposit)} />;
  }
}
