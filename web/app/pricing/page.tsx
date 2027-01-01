import type { Metadata } from "next";
import { Check } from "@/components/icons";
import { PlanTable } from "@/components/home/PlanTable";
import { Band } from "@/components/site/Band";
import { PublicFooter } from "@/components/site/PublicFooter";
import { PublicHeader } from "@/components/site/PublicHeader";
import { cents, INSTANT_PAYOUT } from "@/lib/pricing";
import { shared } from "@/lib/share";

export const metadata: Metadata = {
  title: "Pricing",
  ...shared("jwallet pricing", "Stamps and cash back in every plan, the free one too. 1.5% when a regular pays from their jwallet balance, 3.3% + 30¢ by card."),
};

const EVERY_PLAN = [
  "Stamp cards and cash back for your regulars",
  "A till for your counter, with tips and staff PINs",
  "Payment by card, by balance, or a bit of both",
  "Prepaid deals, such as pay $50, get $55",
  "An online store for ordering ahead",
  "Passes, memberships and other subscriptions",
  "Payment links and printable QR codes, with no website needed",
  "Full and partial refunds",
  "Dispute replies from the dashboard",
  "Free payouts to your bank, daily or when you choose",
  "Receipts by email",
  "Discount codes",
  "A test mode to practise in",
];

const QUESTIONS = [
  [
    "Do my customers have to load money first?",
    "No. Anyone can scan your code, pay by card without an account, and earn your stamp or cash back. They type an email to keep it, and it waits 30 days for them to sign in with that address. A balance is only there for regulars who want one, and you can give them a reason: pay $50, get $55 to spend with you.",
  ],
  [
    "Who pays for the rewards?",
    "You do, and you decide how much. We set the money aside from your sales as customers earn it. What nobody uses in time comes back to you.",
  ],
  [
    "Whose customers are they?",
    "Yours. Your rewards can only be spent at your shop, and we never send your regulars offers from the shop next door.",
  ],
  [
    "Why is a balance payment so much cheaper?",
    "A card sale has a card fee inside it every time. When a customer adds money once and spends it over many visits, those visits have no card fee, so we charge you less for them.",
  ],
  [
    "What if my customers only pay by card?",
    "They earn your rewards all the same, but a plain card service will usually cost you a little less. jwallet is for shops with regulars. Slide the balance share to zero above and you will see the difference.",
  ],
  [
    "What do my customers pay?",
    "Nothing. Opening a wallet, adding money, paying and sending money to friends are all free for them.",
  ],
  [
    "How do I get my money sooner?",
    `Regular payouts are free and take about two business days. When you cannot wait, an instant payout usually lands within 30 minutes, nights and weekends too. It costs ${INSTANT_PAYOUT.fee_bps / 100}%, at least ${cents(INSTANT_PAYOUT.fee_minimum)}, and you see the fee before you confirm. If your bank cannot take it instantly, it goes the regular way and you pay nothing.`,
  ],
  ["What happens to the fee when I refund someone?", "You return what the customer paid. The fee on the original sale is not returned."],
  ["What does a dispute cost?", "If the bank charges a fee for a disputed card payment, we pass that fee on. We add nothing to it."],
  [
    "Can I change plan later?",
    "Any time. Moving up starts at once and you pay the difference for the days left. Moving down starts when the month you have paid for ends.",
  ],
  [
    "How quickly does a payment go through?",
    "In our own tests a balance payment takes about a tenth of a second once it reaches us. Card payments take as long as the bank does.",
  ],
  ["Is this real?", "jwallet is a demo. The prices are what it would charge, but no real money moves and nobody is billed."],
];

export default function PricingPage() {
  return (
    <div className="flex min-h-dvh flex-col">
      <PublicHeader over="band" />
      <main className="flex-1">
        <Band className="pb-44 md:pb-56">
          <h1 className="font-display rise-in max-w-3xl text-[2.6rem] leading-[1.04] text-balance md:text-[4.25rem]">Free to start. Loyalty included.</h1>
          <p className="text-muted-foreground rise-in mt-5 max-w-xl text-lg text-pretty" style={{ "--i": 1 } as React.CSSProperties}>
            Stamps and cash back come with every plan. You pay for the sales you make, and about half as much when a regular pays from their balance.
          </p>
        </Band>
        <div className="rise-in mx-auto -mt-32 max-w-6xl px-5 md:-mt-36" style={{ "--i": 2 } as React.CSSProperties}>
          <PlanTable />
        </div>

        <section aria-labelledby="every-plan" className="mx-auto grid max-w-6xl gap-8 px-5 pt-20 md:grid-cols-[1fr_1.4fr] md:gap-14 md:pt-28">
          <h2 id="every-plan" className="font-display text-[2.15rem] leading-[1.1] text-balance md:text-[2.7rem]">
            In every plan, free one included.
          </h2>
          <ul className="grid gap-x-10 sm:grid-cols-2">
            {EVERY_PLAN.map((item) => (
              <li key={item} className="flex gap-3 border-t py-3.5">
                <Check className="text-primary mt-0.5 size-5 shrink-0" aria-hidden />
                <span className="text-pretty">{item}</span>
              </li>
            ))}
          </ul>
        </section>

        <section aria-labelledby="questions" className="mx-auto grid max-w-6xl gap-8 px-5 py-20 md:grid-cols-[1fr_1.4fr] md:gap-14 md:py-28">
          <h2 id="questions" className="font-display text-[2.15rem] leading-[1.1] text-balance md:text-[2.7rem]">
            Fair questions.
          </h2>
          <dl>
            {QUESTIONS.map(([question, answer]) => (
              <div key={question} className="border-t py-5">
                <dt className="font-semibold">{question}</dt>
                <dd className="text-muted-foreground mt-2 max-w-xl text-pretty">{answer}</dd>
              </div>
            ))}
          </dl>
        </section>
      </main>
      <PublicFooter />
    </div>
  );
}
