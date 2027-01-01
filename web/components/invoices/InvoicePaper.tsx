import { ShopMark } from "@/components/brand/ShopMark";
import { dayText, documentTitle, dueLabel, sums, type InvoiceDocument } from "@/lib/invoices/document";
import { formatMoney } from "@/lib/money";
import { cn } from "@/lib/utils";

// How a bill that is over ended, in green ink. Every other ending is in red.
const DONE = ["Paid", "Accepted"];

// The invoice as the customer holds it: black on white in either theme, because paper is paper. On a phone each line
// takes two rows, so nothing runs off the edge. heading is false where the page already has a title of its own.
export function InvoicePaper({ invoice, heading = true, className }: { invoice: InvoiceDocument; heading?: boolean; className?: string }) {
  const money = (amountMinor: string) => formatMoney({ amountMinor, currency: invoice.currency });
  const Title = heading ? "h1" : "p";
  return (
    <article aria-label={documentTitle(invoice)} className={cn("invoice-paper rounded-3xl bg-white p-6 text-sm text-neutral-950 shadow-xl ring-1 ring-black/6 sm:p-9", className)}>
      <header className="flex items-start justify-between gap-6">
        <div className="min-w-0">
          <ShopMark name={invoice.shop.name} className="mb-3 size-11 text-lg" />
          <p className="font-semibold break-words">{invoice.shop.name}</p>
          <p className="mt-0.5 break-words whitespace-pre-line text-neutral-600">{invoice.shop.address}</p>
          {invoice.shop.taxNumber && <p className="text-neutral-600">Tax number {invoice.shop.taxNumber}</p>}
        </div>
        <div className="shrink-0 text-right">
          <Title className="font-display text-2xl">{invoice.quote ? "Quote" : "Invoice"}</Title>
          <p className="tabular text-neutral-600">{invoice.number ?? "Draft"}</p>
          {invoice.mark && (
            <p
              className={cn(
                "stamp rubber relative mt-4 -mb-3 inline-block rounded-[0.55rem] border-[3px] border-current px-3 pt-1.5 pb-1.5 font-display text-2xl leading-none whitespace-nowrap uppercase sm:text-[2.35rem]",
                DONE.includes(invoice.mark) ? "text-[#33603f]" : "text-[#a8322b]",
              )}
            >
              {invoice.mark}
            </p>
          )}
        </div>
      </header>
      <dl className="mt-7 grid grid-cols-2 gap-x-6 gap-y-4 border-t border-neutral-950 pt-4 sm:grid-cols-[minmax(0,1.6fr)_1fr_1fr]">
        <div className="col-span-2 min-w-0 sm:col-span-1">
          <dt className="text-xs text-neutral-600">{invoice.quote ? "For" : "Bill to"}</dt>
          <dd className="mt-0.5 break-words">
            <span className="font-semibold">{invoice.customer.name || "Your customer"}</span>
            <span className="block whitespace-pre-line text-neutral-600">{[invoice.customer.address, invoice.customer.email].filter(Boolean).join("\n")}</span>
          </dd>
        </div>
        <div>
          <dt className="text-xs text-neutral-600">Date</dt>
          <dd className="mt-0.5 font-semibold">{invoice.issuedOn ? dayText(invoice.issuedOn) : "When sent"}</dd>
        </div>
        <div>
          <dt className="text-xs text-neutral-600">{dueLabel(invoice)}</dt>
          <dd className="mt-0.5 font-semibold">{invoice.dueOn ? dayText(invoice.dueOn) : "Not set"}</dd>
        </div>
      </dl>
      <table className="mt-7 w-full border-collapse">
        <thead className="max-sm:sr-only big-text:sr-only">
          <tr className="border-b border-neutral-300 text-xs text-neutral-600">
            <th scope="col" className="pb-2 text-left font-normal">Description</th>
            <th scope="col" className="pb-2 pl-3 text-right font-normal">Quantity</th>
            <th scope="col" className="pb-2 pl-3 text-right font-normal">Price</th>
            <th scope="col" className="pb-2 pl-3 text-right font-normal">Amount</th>
          </tr>
        </thead>
        <tbody>
          {invoice.lines.map((line, index) => (
            <tr key={index} className="break-inside-avoid border-b border-neutral-200 align-top max-sm:grid max-sm:grid-cols-[1fr_auto] max-sm:gap-x-4 max-sm:py-3">
              <td className="min-w-0 break-words max-sm:col-start-1 sm:py-2.5">{line.name}</td>
              <td className="tabular text-neutral-600 max-sm:col-start-1 max-sm:row-start-2 max-sm:text-xs sm:py-2.5 sm:pl-3 sm:text-right sm:text-neutral-950">
                {line.quantity}
                <span className="sm:hidden"> × {money(line.price)}</span>
              </td>
              <td className="tabular py-2.5 pl-3 text-right max-sm:hidden">{money(line.price)}</td>
              <td className="tabular text-right font-medium max-sm:col-start-2 max-sm:row-start-1 sm:py-2.5 sm:pl-3">{money(line.amount)}</td>
            </tr>
          ))}
        </tbody>
      </table>
      <dl className="mt-4 ml-auto max-w-xs break-inside-avoid space-y-1.5">
        {sums(invoice).map((row, index) => (
          <div key={index} className={cn("flex justify-between gap-6", row.strong ? "pt-1 text-base font-semibold" : "text-neutral-600")}>
            <dt>{row.label}</dt>
            <dd className={cn("tabular", !row.strong && "text-neutral-950")}>{row.amount}</dd>
          </div>
        ))}
      </dl>
      {invoice.note && <p className="mt-7 border-t border-neutral-200 pt-4 break-words whitespace-pre-line text-neutral-600">{invoice.note}</p>}
    </article>
  );
}
