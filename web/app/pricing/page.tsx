import type { Metadata } from "next";
import { Check } from "@/components/icons";
import { PlanTable } from "@/components/home/PlanTable";
import { PublicFooter } from "@/components/site/PublicFooter";
import { PublicHeader } from "@/components/site/PublicHeader";
import { cents, INSTANT_PAYOUT } from "@/lib/pricing";

export const metadata: Metadata = {
  title: "Pricing",
  description: "Free to start. 1.5% when a customer pays from their jwallet balance, 3.3% + 30¢ by card, and lower on the paid plans.",
};

const EVERY_PLAN = [
  "Payment by card, by balance, or a bit of both",
  "Payment links and printable QR codes, with no website needed",
  "Full and partial refunds",
  "Dispute replies from the dashboard",
  "Free payouts to your bank, daily or when you choose",
  "Receipts by email",
  "A test mode to practise in",
  "Client libraries and full docs",
];

const QUESTIONS = [
  [
    "Why is a balance payment so much cheaper?",
    "A card sale has a card fee inside it every time. When a customer adds money once and spends it over many visits, those visits have no card fee, so we charge you less for them.",
  ],
  [
    "What if my customers only pay by card?",
    "Then a plain card service will usually cost you a little less. jwallet is for shops with regulars. Slide the balance share to zero above and you will see the difference.",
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
      <PublicHeader />
      <main className="flex-1">
        <div className="mx-auto max-w-6xl px-5 pt-12 pb-12 md:pt-20 md:pb-16">
          <h1 className="font-display rise-in max-w-3xl text-[2.6rem] leading-[1.04] text-balance md:text-[4.25rem]">Free to start. Cheaper with every regular.</h1>
          <p className="text-muted-foreground rise-in mt-5 max-w-xl text-lg text-pretty" style={{ "--i": 1 } as React.CSSProperties}>
            Pay for the sales you make. When a customer pays from their jwallet balance, you pay about half the rate and nothing extra per sale.
          </p>
        </div>
        <div className="rise-in mx-auto max-w-6xl px-5" style={{ "--i": 2 } as React.CSSProperties}>
          <PlanTable />
        </div>

        <section aria-labelledby="every-plan" className="mx-auto grid max-w-6xl gap-8 px-5 pt-20 md:grid-cols-[1fr_1.4fr] md:gap-14 md:pt-28">
          <h2 id="every-plan" className="font-display text-[2.15rem] leading-[1.1] text-balance md:text-[2.7rem]">
            In every plan, free one included.
          </h2>
          <ul className="grid gap-x-10 sm:grid-cols-2">
            {EVERY_PLAN.map((item) => (
              <li key={item} className="flex gap-3 border-t py-3.5">
                <Check className="mt-0.5 size-5 shrink-0" aria-hidden />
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
