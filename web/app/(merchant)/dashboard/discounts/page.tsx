import type { Metadata } from "next";
import { Suspense } from "react";
import { ArtIcon } from "@/components/art-icons";
import { NewDiscountDialog, StopDiscountDialog } from "@/components/discounts/forms";
import { WithMerchant } from "@/components/merchant/guard";
import { SwitchedOff } from "@/components/merchant/SwitchedOff";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { StatusBadge } from "@/components/StatusBadge";
import { Can } from "@/components/team/Can";
import { Time } from "@/components/Time";
import { Skeleton } from "@/components/ui/skeleton";
import { discountState, offText, rulesText, STATE_LABEL, totals, type Discount } from "@/lib/merchant/discounts";
import { restMoney } from "@/lib/merchant/format";
import { currentTeam, teamApi } from "@/lib/team/api";
import { can } from "@/lib/team/team";

export const metadata: Metadata = { title: "Discounts" };

export default function DiscountsPage() {
  return (
    <>
      <PageHeader
        title="Discounts"
        description="Codes your customers type when they pay, online and at the till."
        actions={
          <Can permission="account.manage">
            <NewDiscountDialog />
          </Can>
        }
      />
      <SwitchedOff feature="discounts" />
      <Suspense fallback={<Skeleton className="h-96 rounded-[2rem]" />}>
        <WithMerchant>{() => Discounts()}</WithMerchant>
      </Suspense>
    </>
  );
}

async function Discounts() {
  const team = await currentTeam();
  const { data } = await teamApi<{ data: Discount[] }>(`/app/organisations/${team.organisation.id}/discounts?merchant_id=${team.merchantId}`);
  if (data.length === 0) {
    return (
      <div className="surface rise-in flex flex-col items-center px-6 py-14 text-center">
        <ArtIcon name="receipt" className="mb-4 size-32" />
        <h2 className="font-display text-2xl">Fill a slow Tuesday</h2>
        <p className="text-muted-foreground mt-2 max-w-sm text-pretty">
          Make a code, say what it takes off, and put it on a flyer or a post. You see what it sold and what it cost you.
        </p>
      </div>
    );
  }
  const manage = can(team, "account.manage");
  return (
    <>
      <Results discounts={data} />
      <ul className="surface rise-in divide-y overflow-hidden" style={{ "--i": 1 } as React.CSSProperties} aria-label="Codes">
        {data.map((discount) => (
          <Row key={discount.id} discount={discount} manage={manage} />
        ))}
      </ul>
    </>
  );
}

function Results({ discounts }: { discounts: Discount[] }) {
  const { uses, sales, given } = totals(discounts);
  const { currency } = discounts[0];
  return (
    <section aria-label="Sold with codes" className="bg-vault ring-foil rise-in relative isolate overflow-hidden rounded-[2rem] p-6 md:p-8">
      <h2 className="text-vault-muted text-sm">Sold with codes</h2>
      <p className="tabular mt-2 text-[2.6rem] big-text:text-[12vw] leading-none font-semibold tracking-tight md:text-[3.4rem]">{restMoney(sales, currency)}</p>
      <p className="text-vault-muted mt-3 text-sm">
        {uses === 0 ? "Nobody has paid with a code yet." : `${uses.toLocaleString("en-US")} ${uses === 1 ? "order" : "orders"}, ${restMoney(given, currency)} taken off. Before fees and refunds.`}
      </p>
    </section>
  );
}

function Row({ discount, manage }: { discount: Discount; manage: boolean }) {
  const state = discountState(discount);
  const used = discount.max_uses ? `${discount.uses} of ${discount.max_uses.toLocaleString("en-US")} used` : `${discount.uses} used`;
  return (
    <li className="flex flex-wrap items-center gap-x-4 gap-y-3 px-5 py-4 md:px-6" data-testid={`discount-${discount.code}`}>
      <div className="min-w-0 flex-1 basis-52">
        <p className="flex flex-wrap items-center gap-x-3 gap-y-1 font-medium">
          <span className="break-all">{discount.code}</span>
          <StatusBadge status={state} label={STATE_LABEL[state]} />
        </p>
        <p className="text-muted-foreground mt-1 text-sm text-pretty">
          {offText(discount)}. {rulesText(discount)}{" "}
          {state !== "ended" && discount.expires_at && (
            <>
              Until <Time at={discount.expires_at} day />.
            </>
          )}
        </p>
      </div>
      <div className="text-sm md:text-right">
        <p className="tabular font-semibold">{restMoney(discount.sales.amount_minor, discount.currency)}</p>
        <p className="text-muted-foreground tabular">{used}</p>
      </div>
      {manage && state !== "ended" && <StopDiscountDialog discount={discount} />}
    </li>
  );
}
