# 0028. Cross-payment fraud detection with Flink

Status: accepted (2027-01-01)

## Source

Stripe detects card testing across all its businesses at once, estimates which of them are under attack, intervenes on a small
share of the traffic, and stops as soon as the attack is over: [The ML flywheel: How we continually improve our models to reduce
card testing](https://stripe.com/gb/blog/the-ml-flywheel-how-we-continually-improve-our-models-to-reduce-card-testing) by Ryan
Drapeau and Inayat Khosla (12 December 2024). They use trained models. We adopted detection across shops and controls that expire
automatically, and kept explainable rules, for the reason given in [0016](0016-fraud-checks.md).

## Context

Core checks every payment before money moves, against what the same customer, browser, network and shop did before. A careful
attacker spreads the activity: a stolen card tried once at each of thirty shops, or money passed through four accounts. Each
payment looks harmless on its own, and core approves all of them. Detecting the pattern requires state across all customers'
payments, joined in ways that would be too slow to query during a payment.

We had dropped stream processing ([0002](0002-outbox-via-changefeeds.md)), because nothing needed it. This use case does.

## Decision

**It supplements core's checks and replaces none.** Flink reads the results of core's checks, and its findings are returned as an
additional input for later checks. Core never waits for Flink. If Flink is down, core's own checks continue unchanged.

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/patterns-dark.svg"><img src="../images/patterns-light.svg" width="100%" alt="Core runs its rule checks on every payment before money moves, and stores each check in CockroachDB. A changefeed sends checks of card payments and transfers to Kafka. Flink, in Python, keeps state by customer, network and shop, and detects four patterns: card testing, rapid pass-through, account takeover and card cash-out. Its state and Kafka offsets are checkpointed together every ten seconds. Findings return through Kafka to core about a second later, and the next matching check is held for review or refused. If Flink stops, core continues with its own checks."></picture>

**Patterns**

| Pattern | Condition | Action |
| --- | --- | --- |
| Card testing across shops | Within 10 minutes, most cards of unknown customers are declined at 8 shops or more, and at more shops than expected by chance | For 15 minutes guests paying amounts similar to the tested ones must sign in |
| Rapid pass-through | Three transfers in a row, each to a new recipient, each passing on 70 to 110% within an hour, from $50 | For a day, transfers by or to the accounts involved are held for manual review |
| Account takeover | 4 customers from one network within an hour, or 3 customers paying one person within a day, each from a new browser to a new recipient | The same: a day for the recipient, 6 hours for new browsers on the network |
| Card cash-out | New accounts send one person, or one new account sends 4 people, money just added by card, $200 or $300 in total | The same, for a day |

**Flink, in Python.** The difficult part is keeping state for a large number of customers and checkpointing it together with the
Kafka offsets, so that both are consistent after a crash. Flink provides this. The patterns themselves are plain Python without
any Flink dependency (`patterns.py`), so tests, the drill and `risk-replay --watch` run the same code.

**Findings are emitted immediately.** Stream processors usually wait for late events before they produce a result. That would be
too slow here. Every operator re-evaluates its pattern whenever an event arrives, late or not, so order does not matter. Flink's
watermark only decides when state can be discarded.

**Processing is idempotent.** Everything between the database and core delivers at least once. Operators store checks by id
instead of counting messages, a finding has the same id each time it is detected, and core keeps the newest row for each. So even
losing Flink's entire state is safe: it reads the topic from the beginning and produces the same findings.

**A direct changefeed, not the outbox.** Checks are already stored as rows. The changefeed reads that table, so a payment writes
no additional data. It excludes payments from a balance, which are the majority of checks and which no pattern uses.

**Hot keys.** Card testing detection combines all shops in one operator. Each shop is therefore pre-aggregated per minute and
emits at most one total a second. State per customer is limited to the newest 200 events.

**Each shop counts once.** An attack on a single shop is handled by core and must not affect the others. So card testing detection
counts shops, not cards, and only cards that reached the bank. If refused cards counted, the refusals would keep the control
active indefinitely.

## Alternatives

- **A window query in the database for each payment.** The chain needs a join of transfers with themselves, on every transfer. It
  would slow down every payment to detect something that can be detected a second later.
- **A custom consumer that keeps its state in Redis.** It is less to run. But state and Kafka offsets would be saved separately,
  and a crash between the two would lose or repeat events. Solving that means rebuilding part of Flink.
- **Flink SQL.** Shorter for the simple counts, but it waits for windows to close, and tests would need Flink.
- **Flink in the payment path.** Then payments would stop when Flink does.

## Consequences

- The first payments of a pattern always go through. Only later ones are stopped.
- It takes about a second from the last payment of a pattern to the first check that uses the finding
  ([scorecard](../scorecard.md#cross-payment-fraud-detection)). A faster attacker gets one more attempt.
- About 1.3 GB of memory more. `make stack` leaves it out, `make demo` has it.
- It adds two processes that can fail, monitored by three alerts ([runbook](../runbooks/fraud.md#fraudwatchstopped)).
- A changefeed ends when its table is truncated. The demo's nightly reset therefore deletes the checks instead.
- What it does not detect: the same card entered twice, because Stripe gives it a new id each time and we do not store its
  fingerprint; money split into several transfers, or held for more than an hour; card testing hidden among many successful
  payments by the same attackers at the same shops.
- The thresholds were set on synthetic history. Some honest behaviour matches a pattern (a family passing on rent, a treasurer).
  That is why transfers are held for manual review and never refused because of it.
