import type { PaymentLink } from "@/graphql/paymentLinks";
import { StatusCard } from "../../checkout/[orderId]/parts";

const WHY = {
  SOLD_OUT: ["Sold out", "has sold every one of these."],
  CLOSED: ["No longer on sale", "has stopped selling this."],
  PAUSED: ["Not taking payments right now", "cannot take payments at the moment. Try again later."],
} as const;

export function NotForSale({ link, action }: { link: PaymentLink; action?: React.ReactNode }) {
  const [title, reason] = WHY[link.availability as keyof typeof WHY];
  return (
    <StatusCard art="receipt" title={title} action={action}>
      <span className="text-foreground font-medium">{link.title}</span>. {link.merchantName} {reason}
    </StatusCard>
  );
}
