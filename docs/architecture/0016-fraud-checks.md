# 0016. Fraud scoring before money moves

Status: accepted (2026-12-29). [0028](0028-fraud-across-payments.md) adds detection across many payments

## Context

A shop loses twice to fraud: the goods, and later the money when the card's owner disputes. Criminals also try stolen card numbers
on small shops, take over customers' accounts, and open shops that sell nothing. A typical filter can cost a small shop more than
the fraud does, because it rejects honest customers without an explanation. A check before every payment is also one more
component that can make payments fail.

## Decision

- **Core checks, before its own transaction.** `Risk.check` runs first, on its own few database connections with a time limit of
  150 ms each query. Inside the payment's transaction the use case only applies the result. A slow check never holds a payment's
  locks.
- **Explainable scoring.** Rules add up to a score from 0 to 100, and each records its reason in plain language
  (`ruby/core/packs/risk/app/services/risk/rules.rb`). There is no trained model: there is no real fraud here to train it on, and
  staff must be able to explain a rejection.
- **From 60 a payment goes to manual review, from 90 it is refused.** The effect of a review depends on the type of transaction:

  | | 60 and more | 90 and more |
  |---|---|---|
  | Payment to a shop | Goes through. The shop's money is held until staff decide | Refused. A guest may sign in and pay |
  | Transfer, top-up, payout | Blocked for now. Once staff approve, the customer can retry for 72 hours | The same |

  A score alone never refuses a transfer, a top-up or a payout for good. Only a person or a list does that.
- **More specific rules take precedence.** The order is: block and allow lists, staff decisions on the same customer, card or
  device in the last 30 days, the shop's own limit for guests, rules written by staff, and only then the score.
- **When the check is unavailable, fixed amount limits apply.** Up to $200 by card, $500 from a balance, $200 for a top-up or
  transfer go ahead. Payments above that are held; larger transfers, larger top-ups and all payouts wait until the check works
  again. After five failures in a row a circuit breaker skips the check for five seconds, so a broken check adds no delay.
- **Networks and devices are stored only as hashes.** edge_api sends core keyed hashes of the IP address and of a random id kept
  in the browser. Addresses shared by many honest people (a market, a mobile network) count only together with declined cards, and
  only for unknown customers.
- **Shared networks are handled separately.** On a shared network a browser counts once however often it is declined, and not at
  all once one of its cards succeeds. Nobody is blocked unless most browsers there were declined. A payment for a sale rung up at
  the till leaves the network out entirely: only the phone's own declines, that one sale (five cards) and a till where most sales
  are declined count. The shop's web pages and its till are scored separately, so an attack on one does not block the other. Known
  limit: while somebody on a cafe's Wi-Fi clears the browser for every card, a new customer there who pays online and not at the
  till may be blocked for up to an hour.
- **Refusals do not reveal the rule.** The customer is told what they can do next, never which rule applied. A refusal is final
  for its idempotency key, like every other.
- **Staff decide in the ops console, core decides who may.** A decision goes to core with the operator's own session, moves the money, writes to
  the customer and to the audit log in one transaction (`RiskDesk`). Operators settle reviews and keep the lists; only
  administrators write rules, and a rule is tried on the last 30 days before it can be switched on.
- **Shops see outcomes, not scores.** The Protection page lists what was blocked or is in review, with reasons written for shops,
  never a name or a score. A shop chooses one of three protection levels and can require unknown customers to sign in above an
  amount.
- **Rules are backtested.** `ruby/core/bin/risk-replay` runs the full history through the current rules, with the data available
  at each moment, and counts the honest customers blocked. Run it before changing a rule.

## Consequences

- Each payment does two more reads, about 9 ms (`docs/scorecard.md`).
- The result of a check is written after the payment. If core crashes at that moment the record is lost; the money and any review
  are not.
- Concurrent payments do not see each other in their checks. Limits that must hold exactly stay where they were, inside the
  transaction (wallet limits, balances).
- A refund or a dispute releases or takes over what was kept back, so money is never kept twice.
- `RISK_MODE=observe` scores everything and blocks nothing. Test stacks use it, and it is the recommended first step for a live
  shop.
- The rules were written and tuned on synthetic history. Real figures need real traffic.
