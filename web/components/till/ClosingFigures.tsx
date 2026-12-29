import { Time } from "@/components/Time";
import { restMoney } from "@/lib/merchant/format";
import { percent } from "@/lib/tax";
import type { Closing } from "@/lib/till/types";

type Row = [string, React.ReactNode];

// Everything a closing counted, as lines for a receipt. The amounts are missing for a cashier.
export function closingRows({ money, currency, ...closing }: Closing): Row[] {
  const text = (minor: number) => restMoney(minor, currency);
  const less = (minor: number) => (minor ? `−${text(minor)}` : text(0));
  const some = (label: string, minor: number, value = text(minor)): Row[] => (minor ? [[label, value]] : []);
  return [
    ["Sales", closing.sales],
    ...(closing.refunds || !money ? [["Refunds", closing.refunds] as Row] : []),
    ...(money
      ? [
          ...some("Of which tips", money.tips),
          ...money.taxes.filter((tax) => tax.amount).map((tax): Row => [`Includes ${tax.name} ${percent(tax.percent_ppm)}`, text(tax.amount)]),
          ["From balances", text(money.from_balance)] as Row,
          ["From cards", text(money.from_card)] as Row,
          ...some("Paid ahead, spent now", money.from_prepaid),
          ...some("Rewards you gave", money.rewards),
          ...some("Taken off with codes", money.discounts),
          ...some("Refunded", money.refunded, less(money.refunded)),
          ["Fees", less(money.fees)] as Row,
          ["Kept", text(money.taken - money.refunded - money.fees)] as Row,
        ]
      : []),
    ...(closing.opened ? [["Since", <Time key="since" at={closing.opened} />] as Row] : []),
    ...(closing.closed ? [["Closed", <Time key="closed" at={closing.closed} />] as Row] : []),
    ...(closing.closed_by ? [["By", closing.closed_by] as Row] : []),
  ];
}

export const closingPlace = ({ register, location }: Pick<Closing, "register" | "location">, shop: string) => [location, register].filter(Boolean).join(", ") || shop;
