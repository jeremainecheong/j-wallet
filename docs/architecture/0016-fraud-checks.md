# 0016. Every payment is checked for fraud before money moves

Status: accepted (2026-12-29). [0028](0028-fraud-across-payments.md) adds what shows only across many payments

## Context

A shop loses twice to fraud: the goods, and later the money when the card's owner disputes. Criminals also try stolen
card numbers on small shops, take over customers' accounts, and open shops that sell nothing. The usual cure is worse for
a small shop than the illness: a filter that turns honest customers away and cannot say why. And a check in front of
every payment is one more thing that can break a payment.

## Decision

- **Core checks, before its own transaction.** `Risk.check` runs first, on its own few database connections with a time limit of 150 ms
  each query. Inside the money's transaction the use case only obeys the answer. A slow check never holds a payment's locks.
- **Points anybody can read.** Rules add up to a score from 0 to 100, and each says what it saw in plain words
  (`ruby/core/packs/risk/app/services/risk/rules.rb`). There is no trained model: there is no real fraud here to train it on, and staff must
  be able to explain a no.
- **From 60 a person looks, from 90 a payment is refused.** What waiting means depends on who would suffer:

  | | 60 and more | 90 and more |
  |---|---|---|
  | Payment to a shop | Goes through. What the shop would get is kept back until staff decide | Refused. A guest may sign in and pay |
  | Transfer, top-up, payout | Does not happen yet. Once staff approve, asking again works for 72 hours | The same |

  A score alone never refuses a transfer, a top-up or a payout for good. Only a person or a list does that.
- **More particular words win.** A blocked or trusted list, then what staff decided on the same thing in the last 30 days,
  then a shop's own limit for guests, then rules staff wrote, and only then the score.
- **When the check is down, amounts decide.** Up to $200 by card, $500 from a balance, $200 for a top-up or transfer go ahead.
  Payments above that are held; larger transfers, larger top-ups and all payouts wait until the check works again.
  After five failures in a row core stops asking for five seconds, so a broken check costs nothing.
- **Places are compared, never known.** edge_api sends core keyed hashes of the network address and of a random id kept in the
  browser. Addresses many honest people share (a market, a phone network) count only with declined cards, and only for somebody we do not know.
- **One person's declined cards are not the whole cafe's.** On a shared network a browser counts once however often it is declined, not at
  all once a card of its works, and nobody is stopped unless most browsers there were declined. A payment for a sale rung up at the till
  leaves the network out entirely: only the phone's own declines, that one sale (five cards) and a till where most sales are declined count.
  The shop's pages and its counter are judged apart, so an attack on one leaves the other open. What remains: while somebody on the cafe's Wi-Fi
  cleans the browser for every card, a newcomer there who pays on a page and not at the counter may be stopped for up to an hour.
- **Refusals do not teach.** The customer hears what they can do, never which rule it was. A refusal is final for its
  idempotency key, like every other.
- **Staff decide in the ops console, core decides who may.** A decision goes to core with the operator's own session, moves the money, writes to
  the customer and to the audit log in one transaction (`RiskDesk`). Operators settle reviews and keep the lists; only
  administrators write rules, and a rule is tried on the last 30 days before it can be switched on.
- **A shop sees results, not suspicions.** Its Protection page has what was stopped or is being checked, with reasons in its own words, never a name
  or a score. It chooses between three levels of care and may ask strangers to sign in above an amount.
- **The past is a test.** `ruby/core/bin/risk-replay` puts all history through the current rules, as it was at each moment, and
  counts the honest people stopped. Run it before changing a rule.

## Consequences

- A payment waits for two more reads, about 9 ms (`docs/scorecard.md`).
- What a check found is written after the payment. If core dies in that moment the note is lost; the money and any review are not.
- Two payments in the same instant do not see each other in their checks. Limits that must hold exactly stay where they were, inside
  the transaction (wallet limits, balances).
- A refund or a dispute releases or takes over what was kept back, so money is never kept twice.
- `RISK_MODE=observe` scores everything and stops nothing. Test stacks use it, and it is the way to start on a live shop.
- The rules were written and tuned by us on invented history. Real numbers need real traffic.
