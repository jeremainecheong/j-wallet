# 0013. Customer consent for data sharing and messages

Status: accepted (2026-12-29)

## Context

A shop wants to know who its regulars are, notice when one stops coming, and write to them. The payment system already knows all
of it: every order names a buyer with an email address. But buying something is not consent to share that data. It is personal
data, which needs a legal basis and a way to withdraw consent.

## Decision

- **Shops see visits, but not identities.** Every customer is listed with a code, visits, spending and last visit, because those
  are the shop's own sales. A first name and email show only after the customer agrees, and disappear when they stop. Last names
  never show. The list cannot be exported: a copy would remain after the customer withdraws consent.
- **Consent is requested once.** The question comes after payment, so it cannot block a sale. A refusal is stored too, so nobody
  is asked twice. Each answer is logged with the version of the text that was shown.
- **One-tap unsubscribe.** Every message ends with a link that unsubscribes from that shop without signing in, and carries the
  headers that give mail apps their own unsubscribe button (RFC 8058). The wallet lists every shop with the same switch.
- **jwallet enforces the message limit.** At most one message per customer and shop in seven days, whether written by hand or sent
  automatically. The limit and the consent are checked by updating the consent row in the transaction that queues the message, so
  concurrent senders or a late unsubscribe cannot bypass it.
- **Messages cannot contain URLs.** The only button is one of the shop's own payment links. Otherwise a compromised shop account
  could send phishing messages from a trusted sender.
- **Figures are computed asynchronously.** Visits and customers are read from orders, refunds and disputes when somebody looks,
  and by the recovery sweep. Payments do no extra work, and a wrong figure can always be recomputed.
- **The return rate uses a fixed 30-day window.** A first-time customer counts as returned if they visit again on another day, by
  the shop's calendar, within 30 days. Customers whose 30 days are not over are left out, because they would lower the rate.
- **A message can mention a reward that only the customer sees.** The shop ticks one box, and each email then shows that person's
  available reward. The shop gets no additional data.
- **Correlation is not presented as causation.** A visit within 14 days of a message is shown as "followed". Some customers would
  have come anyway, and the pages say so.

## Consequences

- The list can be a second behind the till. A long history is counted in steps, and the page says when counting is not finished.
- Refunds name their shop (`payments.refunds.merchant_id`), so a shop's changed refunds are found by an index.
- A fully refunded visit is not counted. A reward does not count as spending, but the visit does.
- People who pay by card without an account are not customers here: there is nobody to ask.
- Deleting an account must call `Customers.forget!`.
