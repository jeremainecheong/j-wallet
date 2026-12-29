// What must be settled before an account can be deleted. The keys are PersonalData::Blockers' in core.
export type Blocker = { text: string; link?: { label: string; href: string } };

const BLOCKERS: Record<string, Blocker> = {
  money_left: {
    text: "There is money in your wallet or a savings pot. Spend it, or send it to someone.",
    link: { label: "Send it", href: "/wallet" },
  },
  money_owed: { text: "Your wallet owes money. Add enough to pay it back.", link: { label: "Add money", href: "/wallet" } },
  payment_under_way: { text: "A payment is not finished yet." },
  top_up_under_way: { text: "A top-up is still on its way." },
  refund_under_way: { text: "A refund is still on its way to you." },
  dispute_open: { text: "Your bank is still looking into a payment you questioned." },
  subscription_open: { text: "You still have a subscription at a shop. End it first.", link: { label: "See it", href: "/wallet" } },
  account_stopped: {
    text: "Our support team is looking into your account.",
    link: { label: "Write to us", href: "/help/contact?topic=privacy" },
  },
};

export const blocker = (key: string): Blocker => BLOCKERS[key] ?? { text: "Something about money is still open." };
