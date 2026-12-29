import { ArtIcon } from "@/components/art-icons";
import { Download } from "@/components/icons";
import { Badge } from "@/components/ui/badge";
import { Card, CardAction, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { day, invoiceTitle, money } from "@/lib/billing/plans";
import type { Invoice } from "@/lib/billing/types";

const STATUS: Record<Invoice["status"], { label: string; variant: "success" | "warning" | "destructive" | "secondary" }> = {
  paid: { label: "Paid", variant: "success" },
  open: { label: "Due", variant: "warning" },
  uncollectible: { label: "Unpaid", variant: "destructive" },
  draft: { label: "Not sent yet", variant: "secondary" },
  void: { label: "Cancelled", variant: "secondary" },
};

// Only web addresses become links.
const link = (url: string | null) => (url && /^https?:\/\//.test(url) ? url : null);

export function Invoices({ invoices, action }: { invoices: Invoice[]; action?: React.ReactNode }) {
  return (
    <Card className="gap-2 pb-2">
      <CardHeader className="pb-2">
        <CardTitle>
          <h2>Invoices</h2>
        </CardTitle>
        <CardDescription>What you paid for your plan.</CardDescription>
        {action && <CardAction>{action}</CardAction>}
      </CardHeader>
      {invoices.length === 0 ? (
        <CardContent className="text-muted-foreground flex flex-col items-center gap-3 pt-4 pb-10 text-center text-sm">
          <ArtIcon name="receipt" className="text-foreground/80" />
          No invoices yet. The free plan never sends one.
        </CardContent>
      ) : (
        <ul className="divide-y" data-testid="invoices">
          {invoices.map((invoice) => (
            <Row key={invoice.id} invoice={invoice} />
          ))}
        </ul>
      )}
    </Card>
  );
}

function Row({ invoice }: { invoice: Invoice }) {
  const { label, variant } = STATUS[invoice.status] ?? STATUS.draft;
  const page = link(invoice.url);
  const pdf = link(invoice.pdf_url);
  const name = invoice.number ? `invoice ${invoice.number}` : "this invoice";
  return (
    <li className="flex items-center gap-4 px-6 py-4 big-text:flex-wrap">
      <div className="min-w-0 flex-1 big-text:basis-full">
        <p className="flex flex-wrap items-center gap-x-2.5 font-medium">
          {page ? (
            <a href={page} className="hover:underline">
              {day(invoice.issued_at)}
            </a>
          ) : (
            <span>{day(invoice.issued_at)}</span>
          )}
          <Badge variant={variant}>{label}</Badge>
        </p>
        <p className="text-muted-foreground truncate text-sm">
          {invoice.status === "open" && invoice.next_attempt_at
            ? `We try your card again ${day(invoice.next_attempt_at)}`
            : [invoiceTitle(invoice.description), invoice.number].filter(Boolean).join(", ")}
        </p>
      </div>
      <p className="tabular text-right font-medium">{money(invoice.amount_due)}</p>
      <span className="size-9 shrink-0">
        {pdf && (
          <a
            href={pdf}
            aria-label={`Download ${name}`}
            className="hover:bg-accent focus-visible:ring-ring/50 grid size-9 place-items-center rounded-full outline-none focus-visible:ring-[3px]"
          >
            <Download className="size-4" />
          </a>
        )}
      </span>
    </li>
  );
}
