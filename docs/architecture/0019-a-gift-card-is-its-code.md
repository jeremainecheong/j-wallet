# 0019. A gift card belongs to whoever has its code, until somebody saves it

Status: accepted (2026-12-29)

## Context

A shop's customer buys money for somebody else to spend there. The giver may have no account, and neither may the person it is
for. The money itself is [prepaid money](0017-prepaid-money-is-owed.md); this is about who may spend it and how it gets there.

## Decision

- **A code opens it**, 16 letters and numbers, about 79 bits, so it cannot be guessed. Its address, `/g/<code>`, is the present.
  Whoever has it can spend it, as with cash.
- **Saving it to a wallet ends that.** The credit then has an owner, and the code opens nothing for anybody else, not even what is
  on it or what was written. The giver kept the link, so this is what protects the person it was for.
- **One box at checkout takes both** discount codes and gift cards; the shape tells them apart. Signed in, typing a gift card saves
  it. Without an account it goes on that one order, and the rest stays on the card.
- **An order remembers cards by their credit, not their code**, in the plan that prepaid money already keeps (`prepaid.uses`), so a
  reload, another tip or a discount keeps them. The step just before paying (`UsePrepaid`) lets a card without an owner stay
  and drops one that somebody has saved since.
- **The shop never sees a code.** It sees the last four, the amount, what is left and whether it was saved. Staff can read
  `gifts.cards` and not `gifts.codes`. Whoever bought it without an account gets a signed token for the paid screen, and the email.
- **Words are kept plain.** They go out under our name to somebody who may not know the sender, so a name or message with a web
  address is refused, and so are characters that hide text. They are forgotten after a year.
- **Nothing works before the card is paid for**, and a fraud check or dispute on that payment freezes it.

## Consequences

- A lost link is lost money unless the shop refunds what is left, from the payment that bought it.
- Nothing is sent on a chosen date. The giver can send the link whenever they like.
- The till does not sell them. The poster with the shop's gift page does that without a cashier having to print a code.
- The public demo lets people buy and use cards, but sends no emails and shows none of the words visitors type.
