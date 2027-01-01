import type { Metadata } from "next";
import { ArtIcon } from "@/components/art-icons";
import { NewDiscountDialog, StopDiscountDialog } from "@/components/discounts/forms";
import { WithMerchant } from "@/components/merchant/guard";
import { Bars, Headline, Stage } from "@/components/merchant/Stage";
import { SwitchedOff } from "@/components/merchant/SwitchedOff";
import { PageHeader } from "@/components/shell/ConsoleShell";
import { Soon } from "@/components/shell/Soon";
import { StatusBadge } from "@/components/StatusBadge";
import { Can } from "@/components/team/Can";
import { Time } from "@/components/Time";
import { Skeleton } from "@/components/ui/skeleton";
import { discountState, offText, rulesText, STATE_LABEL, totals, type Discount } from "@/lib/merchant/discounts";
import { restMoney } from "@/lib/merchant/format";
import { currentTeam, teamApi } from "@/lib/team/api";
import { can } from "@/lib/team/team";
import { cn } from "@/lib/utils";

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
      <Soon fallback={<Skeleton className="h-96 rounded-[1.75rem]" />}>
        <WithMerchant>{() => Discounts()}</WithMerchant>
      </Soon>
    </>
  );
}

async function Discounts() {
  const team = await currentTeam();
  const { data } = await teamApi<{ data: Discount[] }>(`/app/organisations/${team.organisation.id}/discounts?merchant_id=${team.merchantId}`);
  if (data.length === 0) {
    return (
      <div className="rise-in flex flex-col items-center px-6 py-14 text-center">
        <ArtIcon name="receipt" className="mb-5 size-40" />
        <h2 className="font-display text-[2.1rem] leading-[0.95]">Fill a slow Tuesday</h2>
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
      <ul className="rise-in divide-y border-y" style={{ "--i": 1 } as React.CSSProperties} aria-label="Codes">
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
  const used = discounts.filter((one) => one.uses > 0).sort((a, b) => b.sales.amount_minor - a.sales.amount_minor);
  return (
    <Stage aria-label="Sold with codes" className="grid items-start gap-x-14 gap-y-9 p-6 md:grid-cols-2 md:p-8">
      <Headline
        label="Sold with codes"
        value={restMoney(sales, currency)}
        note={uses === 0 ? "Nobody has paid with a code yet." : `${uses.toLocaleString("en-US")} ${uses === 1 ? "order" : "orders"}, ${restMoney(given, currency)} taken off. Before fees and refunds.`}
      />
      {used.length > 1 && (
        <Bars label="Sales for each code" rows={used.slice(0, 4).map((one) => ({ key: one.id, name: one.code, value: restMoney(one.sales.amount_minor, currency), size: one.sales.amount_minor }))} />
      )}
    </Stage>
  );
}

function Row({ discount, manage }: { discount: Discount; manage: boolean }) {
  const state = discountState(discount);
  const used = discount.max_uses ? `${discount.uses} of ${discount.max_uses.toLocaleString("en-US")} used` : `${discount.uses} used`;
  return (
    <li className="flex flex-wrap items-center gap-x-6 gap-y-3 py-5 xl:gap-x-8" data-testid={`discount-${discount.code}`}>
      {/* The code as it stands on the flyer. */}
      <p className={cn("ticket font-display w-full px-7 py-5 text-center text-[1.35rem] leading-[1.02] tracking-[0.02em] break-all sm:w-52 xl:w-60", state === "ended" ? "bg-muted text-muted-foreground" : "bg-[#f7e8ae] text-[#161a17]")}>{discount.code}</p>
      <div className="min-w-0 flex-1 basis-52">
        <p className="flex flex-wrap items-center gap-x-3 gap-y-1 text-[1.05rem] font-semibold tracking-tight">
          {offText(discount)}
          <StatusBadge status={state} label={STATE_LABEL[state]} />
        </p>
        <p className="text-muted-foreground mt-1 text-pretty">
          {rulesText(discount)}{" "}
          {state !== "ended" && discount.expires_at && (
            <>
              Until <Time at={discount.expires_at} day />.
            </>
          )}
        </p>
      </div>
      <div className="md:text-right">
        <p className="tabular text-[1.05rem] font-semibold tracking-tight">{restMoney(discount.sales.amount_minor, discount.currency)}</p>
        <p className="text-muted-foreground tabular">{used}</p>
      </div>
      {manage && state !== "ended" && <StopDiscountDialog discount={discount} />}
    </li>
  );
}
