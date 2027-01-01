# 0019. Gift cards as bearer codes

Status: accepted (2026-12-29)

## Context

A shop's customer buys money for somebody else to spend there. The giver may have no account, and neither may the person it is
for. The money itself is [prepaid money](0017-prepaid-money-is-owed.md). This decision covers who may spend it and how it is
delivered.

## Decision

- **A code gives access**: 16 letters and numbers, about 79 bits, so it cannot be guessed. The gift is its link, `/g/<code>`.
  Whoever has the link can spend it, as with cash.
- **Saving it to a wallet disables the code.** The credit then has an owner, and the code shows nothing to anybody else, neither
  the balance nor the message. This protects the recipient, because the giver still has the link.
- **One field at checkout accepts both** discount codes and gift cards; the format tells them apart. Signed in, typing a gift card
  saves it. Without an account it goes on that one order, and the rest stays on the card.
- **An order remembers cards by their credit, not their code**, in the plan that prepaid money already keeps (`prepaid.uses`), so a
  reload, another tip or a discount keeps them. The step just before paying (`UsePrepaid`) lets a card without an owner stay
  and drops one that somebody has saved since.
- **The shop never sees a code.** It sees the last four, the amount, what is left and whether it was saved. Staff can read
  `gifts.cards` and not `gifts.codes`. Whoever bought it without an account gets a signed token for the paid screen, and the email.
- **Messages are restricted.** They are sent in our name to somebody who may not know the sender, so a name or message that
  contains a URL or characters that hide text is rejected. They are deleted after a year.
- **A gift card is active only once it is paid for**, and a fraud check or dispute on that payment freezes it.

## Consequences

- A lost link is lost money unless the shop refunds what is left, from the payment that bought it.
- Scheduled delivery is not supported. The giver can send the link at any time.
- The till does not sell them. The poster with the shop's gift page does that without a cashier having to print a code.
- The public demo lets people buy and use cards, but sends no emails and shows none of the words visitors type.
