import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { ReceiptCoin, ReceiptPaper } from "@/components/buyer/ReceiptPaper";
import { ArrowLeft } from "@/components/icons";
import { QrImage } from "@/components/links/QrImage";
import { RefundDialog } from "@/components/merchant/forms";
import { BackLink } from "@/components/shell/BackTo";
import { Soon } from "@/components/shell/Soon";
import { Time } from "@/components/Time";
import { WithTill } from "@/components/till/guard";
import { TillPage } from "@/components/till/TillPage";
import { Skeleton } from "@/components/ui/skeleton";
import { ApiError } from "@/lib/edge";
import { restMoney } from "@/lib/merchant/format";
import { siteOrigin } from "@/lib/origin";
import { qrFor } from "@/lib/qr";
import { percent } from "@/lib/tax";
import { taxName } from "@/lib/taxText";
import { can, type Team } from "@/lib/team/team";
import { tillApi } from "@/lib/till/api";
import { PAID_WITH, taxOnTop, type Sale } from "@/lib/till/types";

export const metadata: Metadata = { title: "Sale" };

type Params = Promise<{ id: string }>;

export default function SalePage({ params }: { params: Params }) {
  return (
    <TillPage
      title="Sale"
      action={
        <BackLink href="/till/sales" className="text-muted-foreground hover:text-foreground inline-flex items-center gap-2 text-sm">
          <ArrowLeft className="size-4" aria-hidden /> All sales
        </BackLink>
      }
    >
      <Soon fallback={<Skeleton className="mx-auto h-[36rem] w-full max-w-sm rounded-[1.75rem]" />}>
        <WithTill>{(team) => Details(team, params)}</WithTill>
      </Soon>
    </TillPage>
  );
}

async function Details(team: Team, params: Params) {
  const { id } = await params;
  const sale = await tillApi<Sale>(`/sales/${encodeURIComponent(id)}`, team.merchantId).catch((error: unknown) => {
    if (error instanceof ApiError && error.status === 404) return null;
    throw error;
  });
  if (!sale || sale.status !== "paid") notFound();
  const money = (minor: number) => restMoney(minor, sale.currency);
  // A receipt for what they paid now, or for the gift card or deal that covered it all.
  const ahead = sale.paid_with === "prepaid" ? 0 : sale.prepaid;
  const left = sale.total - sale.refunded;
  const name = team.organisation.name;
  return (
    <div className="grid items-start gap-x-14 gap-y-10 md:grid-cols-[minmax(0,24rem)_minmax(0,1fr)]">
      <ReceiptPaper
        name={name}
        coin={<ReceiptCoin name={name} />}
        amount={money(sale.total - ahead - (sale.reward?.used ?? 0))}
        rows={[
          ...sale.lines.map((line): [string, React.ReactNode] => [`${line.quantity > 1 ? `${line.quantity} × ` : ""}${line.name}${line.detail ? `, ${line.detail}` : ""}`, money(line.price * line.quantity)]),
          ...(sale.discount && sale.tax_added ? [[taxName(sale.taxes ?? []), money(taxOnTop(sale))] as [string, React.ReactNode]] : []),
          ...(sale.discount ? [["Code", `−${money(sale.discount)}`] as [string, React.ReactNode]] : []),
          ...(sale.taxes ?? [])
            .filter((tax) => tax.amount)
            .map((tax): [string, React.ReactNode] => [`${sale.tax_added && !sale.discount ? "" : "Includes "}${tax.name} ${percent(tax.percent_ppm)}`, money(tax.amount)]),
          ...(sale.tip ? [["Tip", money(sale.tip)] as [string, React.ReactNode]] : []),
          ...(ahead ? [["Paid ahead", `−${money(ahead)}`] as [string, React.ReactNode]] : []),
          ...(sale.reward?.used ? [["Their reward", `−${money(sale.reward.used)}`] as [string, React.ReactNode]] : []),
          ["Paid", <Time key="paid" at={sale.paid} />],
          ...(sale.paid_with && sale.reward?.used !== sale.total ? [["With", PAID_WITH[sale.paid_with]] as [string, React.ReactNode]] : []),
          ...(sale.location ? [["At", sale.location.name] as [string, React.ReactNode]] : []),
          ...(sale.taken_by ? [["Taken by", sale.taken_by] as [string, React.ReactNode]] : []),
          ...(sale.refunded > 0 ? [["Refunded", money(sale.refunded)] as [string, React.ReactNode]] : []),
        ]}
        reference={sale.confirmation}
      />
      <div className="space-y-10">
        <section className="space-y-4">
          <h2 className="font-display text-2xl">Receipt</h2>
          <div className="flex flex-wrap items-center gap-5">
            <QrImage qr={qrFor(`${await siteOrigin()}${new URL(sale.url).pathname}`)} label="Code for the customer's receipt" className="w-36 rounded-xl" />
            <p className="text-muted-foreground max-w-64 flex-1 text-pretty">The customer scans this to see the receipt again. It is the same address they paid at.</p>
          </div>
        </section>
        <section className="space-y-4 border-t pt-8">
          <h2 className="font-display text-2xl">Refund</h2>
          {left <= 0 ? (
            <p className="text-muted-foreground">All of it has gone back to the customer.</p>
          ) : (can(team, "payments.manage") || can(team, "location.run")) && sale.order ? (
            <>
              <p className="text-muted-foreground text-pretty">The money goes back to where it came from: the customer&apos;s balance or their card.{sale.reward?.used ? " The part their reward covered goes back to their reward, last." : ""}{sale.prepaid ? " What they had paid ahead goes back to spend here." : ""}</p>
              <RefundDialog orderId={sale.order} saleId={sale.id} currency={sale.currency} remaining={money(left)} />
            </>
          ) : (
            <p className="text-muted-foreground text-pretty">
              Ask a manager. They can sign in on any phone, open the till and refund this sale.
            </p>
          )}
        </section>
      </div>
    </div>
  );
}
