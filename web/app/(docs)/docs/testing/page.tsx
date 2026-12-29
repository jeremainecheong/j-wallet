import type { Metadata } from "next";
import { DocTitle, H2, Ic, Next, P, Table } from "@/components/docs/prose";
import { TEST_CARDS, formatCardNumber } from "@/lib/testCards";

export const metadata: Metadata = { title: "Test cards", description: "Cards that succeed, decline, dispute or ask for a bank check." };

const CARDS = [
  ["pm_card_visa", "The payment succeeds"],
  ["pm_card_mastercard", "The payment succeeds"],
  ["pm_card_amex", "The payment succeeds"],
  ["pm_card_chargeDeclined", "The bank says no"],
  ["pm_card_chargeDeclinedInsufficientFunds", "Declined for insufficient funds"],
  ["pm_card_chargeDeclinedExpiredCard", "Declined because the card expired"],
  ["pm_card_chargeDeclinedIncorrectCvc", "Declined for a wrong security code"],
  ["pm_card_threeDSecure2Required", "The bank asks the buyer to approve it first"],
  ["pm_card_createDispute", "Succeeds, then the buyer disputes it"],
  ["pm_card_refundFail", "Succeeds, but a refund to it fails later"],
];

function cardNumber(id: string) {
  const card = TEST_CARDS.find((test) => test.id === id);
  if (!card) throw new Error(`The card form does not know ${id}`);
  return formatCardNumber(card.number);
}

export default function Testing() {
  return (
    <div className="max-w-3xl">
      <DocTitle title="Test cards">Nothing here moves real money. Each card behaves the same way every time, so you can try the bad days too.</DocTitle>
      <H2>Cards</H2>
      <P>
        At checkout, type the number with any future expiry date and any security code. From your server, pass the name as{" "}
        <Ic>payment_method</Ic> when you pay an order.
      </P>
      <Table
        head={["Number", "What happens", "Name"]}
        rows={CARDS.map(([id, text]) => [
          <span key="n" className="tabular whitespace-nowrap">
            {cardNumber(id)}
          </span>,
          text,
          <Ic key="id">{id}</Ic>,
        ])}
      />
      <H2>Buyers</H2>
      <P>
        A card needs no account: pay as anyone. To try paying from a balance, choose to sign in, continue as a sandbox guest, then open the
        wallet and add test funds.
      </P>
      <H2>What to try before you launch</H2>
      <Table
        head={["Do this", "Your shop should"]}
        rows={[
          ["Pay with a declined card, then a good one", "Ship once, after order.completed"],
          ["Close the browser right after paying", "Still ship, because the webhook does not need the buyer"],
          ["Send the same event again", "Do nothing the second time"],
          ["Stop your server, pay, start it again", "Catch up when the next try arrives"],
          ["Refund half, then the rest", "Show both refunds, and refuse a third"],
          ["Pay with pm_card_createDispute", "Tell someone before evidence_due_by"],
        ]}
      />
      <Next
        links={[
          { href: "/docs/api/card-payments", title: "Card payments", text: "Pay an order from your server, capture or void it." },
          { href: "/docs/api/disputes", title: "Disputes", text: "Answer one with evidence, or accept it." },
        ]}
      />
    </div>
  );
}
