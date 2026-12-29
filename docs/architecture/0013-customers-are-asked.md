# 0013. A shop sees a customer once the customer says so

Status: accepted (2026-12-29)

## Context

A shop wants to know who its regulars are, notice when one stops coming, and write to them. The payment system already
knows all of it: every order names a buyer with an email address. Handing that over because somebody bought a coffee is
what makes people pay in cash. It is also personal data, which needs a reason and a way out.

## Decision

- **Visits are the shop's, the person is not.** Every customer shows up with a code, visits, spending and last visit, because those are
  the shop's own sales. A first name and email show only after the customer agrees, and disappear when they stop.
  Last names never show. There is no download of the list: a copy would outlive the customer's no.
- **One question, once.** It comes after paying, never before, so it cannot stand in the way of a sale. "No thanks" is kept too, so nobody is
  asked twice. Each answer goes to a log with the version of the words that were shown.
- **The way out is one tap.** Every message ends with a link that stops that shop without signing in, and carries the headers
  that give mail apps their own unsubscribe button (RFC 8058). The wallet lists every shop with the same switch.
- **jwallet keeps the limit, not the shop.** At most one message per customer and shop in seven days, whether written by hand or sent
  automatically. The limit and the consent are checked by updating the consent row in the transaction that queues the message, so
  two senders or a late "stop" cannot slip past each other.
- **Messages carry no web addresses.** The only button is one of the shop's own payment links. Otherwise a taken-over shop account is a
  phishing service with a trusted sender.
- **Figures are worked out after the fact.** Visits and customers are read from orders, refunds and disputes when somebody looks,
  and by the recovery sweep. Paying for something does no extra work, and a wrong figure can always be counted again.
- **"Came back" gives everybody the same 30 days.** A first-time customer came back when they were in again on another day, by the
  shop's calendar, within 30 days. The figure leaves out people who still have time, or a shop's newest customers would drag it down.
- **A message can mention a reward, and only the customer sees which.** The shop ticks one box; each email then says what that person has
  waiting. The shop learns no more than it knew.
- **"Followed", not "caused".** A visit within 14 days of a message counts as following it. Some of them would have come anyway,
  and the pages say so.

## Consequences

- The list can be a second behind the till. A shop with a long history is counted in steps, and the page says when it is not done.
- Refunds name their shop (`payments.refunds.merchant_id`), so a shop's changed refunds are found by an index.
- A visit refunded in full is not a visit. A reward does not count as spending, but the visit does.
- People who pay by card without an account are not customers here: there is nobody to ask.
- Deleting an account must call `Customers.forget!`.
