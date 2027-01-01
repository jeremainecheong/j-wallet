# 0028. Fraud that no single payment shows is found in a stream of all of them

Status: accepted (2027-01-01)

## Where this comes from

Stripe looks for card testing across all its businesses at once, estimates which of them are under attack, steps in on a small slice of the
traffic, and eases off as soon as the attack is over: [The ML flywheel: How we continually improve our models to reduce card
testing](https://stripe.com/gb/blog/the-ml-flywheel-how-we-continually-improve-our-models-to-reduce-card-testing) by Ryan Drapeau and
Inayat Khosla (12 December 2024). They use trained models. We took the idea of looking across shops and of controls that end by
themselves, and kept to rules that can be explained, for the reason given in [0016](0016-fraud-checks.md).

## Context

Core checks every payment before money moves, against what the same customer, browser, network and shop did before. A careful thief spreads
out: a stolen card tried once at each of thirty shops, or money that hops through four accounts. Every single check is harmless, and
core passes all of them. Seeing it takes memory across everybody's payments, joined in ways a payment has no time to ask the database for.

We had dropped stream processing ([0002](0002-outbox-via-changefeeds.md)), because nothing needed it. This does.

## Decision

**It adds to core's checks and replaces none.** Flink reads the checks core has made, and what it finds comes back as one more fact for later checks.
Core never waits for Flink. If Flink is gone, everything goes on as before it existed.

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/patterns-dark.svg"><img src="../images/patterns-light.svg" width="100%" alt="Core checks every payment by itself before money moves, and keeps the check in CockroachDB. A changefeed sends checks of card payments and transfers to Kafka. Flink, in Python, remembers them by customer, network and shop, and looks for four patterns: a wave of stolen cards, money passed along, accounts taken over, and card money moved on. It saves its memory together with its place in Kafka every ten seconds. What it finds goes back through Kafka to core, about a second later, and the next check that belongs to the pattern waits for a person or is refused. If Flink stops, core goes on by itself."></picture>

**What it looks for**

| Pattern | What is seen | What follows |
| --- | --- | --- |
| A wave of stolen cards | Within 10 minutes, most strangers' cards are declined at 8 shops or more, and at more shops than chance explains | For 15 minutes guests with amounts like those being tried must sign in |
| Money passed along | Three transfers in a row, each to somebody new, each passing on 70 to 110% within an hour, from $50 | For a day, transfers by or to the people it went through wait for a person |
| Accounts taken over | From one network 4 customers within an hour, or to one person 3 within a day, each from a new browser to somebody they never paid | The same: a day for the person, 6 hours for new browsers on the network |
| Card money moved on | New accounts bring one person, or one new account hands 4 people, money just added by card, $200 or $300 in all | The same, for a day |

**Flink, in Python.** What is hard to write by hand is memory for very many people, saved together with the place in Kafka, so that after a crash both
return to the same moment. That is Flink's trade. The patterns themselves are plain Python without any Flink (`patterns.py`), so tests, the drill and
`risk-replay --watch` run the very same code.

**A finding never waits.** Streams usually wait until late events have surely arrived. A thief is quicker. Every step judges again whenever something
arrives, late or not, so order does not matter. Flink's clock (the watermark) only decides what may be forgotten.

**Twice is the same as once.** Everything between the database and core delivers at least once. Steps keep checks by id instead of counting messages, a finding
has the same id each time it is found, and core keeps the newest row for each. So even losing Flink's memory altogether is safe: it reads the
topic from the beginning and finds the same.

**A straight changefeed, not the outbox.** Checks are already rows. The changefeed reads the table itself, so a payment writes nothing more. It leaves out
payments from a balance, which are most of all checks and which no pattern reads.

**Busy keys.** All shops meet in one step for the wave. Each shop therefore first adds up its own minute, and passes on at most one total a second. Memory
for one person is limited to the newest 200 things.

**One voice for each shop.** An attack on a single shop is core's to stop, and must not close the others. So a wave counts shops, not cards, and only cards that
reached the bank: if refused ones counted, refusing would be the reason to go on refusing.

## Alternatives

- **A window query in the database for each payment.** The chain needs a join of transfers with themselves, on every transfer. It would make every
  payment slower to catch what a second later is early enough for.
- **A consumer of our own that keeps its memory in Redis.** It is less to run. Memory and place in Kafka would be saved separately, and a crash between
  the two loses or repeats something. Getting that right is writing a small Flink.
- **Flink SQL.** Shorter for the simple counts, but it waits for windows to close, and tests would need Flink.
- **Flink in front of each payment.** Then payments stop when Flink does.

## Consequences

- The first steps of a pattern always go through. It stops the next ones.
- About a second passes from the last step to the first check that knows ([scorecard](../scorecard.md#cross-payment-fraud-detection)). A thief quicker than that gets one more try.
- About 1.3 GB of memory more. `make stack` leaves it out, `make demo` has it.
- Two more things can stop, and three alerts watch them ([runbook](../runbooks/fraud.md#fraudwatchstopped)).
- A changefeed ends when its table is truncated. The demo's nightly start therefore deletes the checks instead.
- What it does not see: the same card typed in twice, because Stripe gives it a new id each time and we do not keep its fingerprint; money split into several
  transfers, or resting for more than an hour; a wave hidden among many successful payments by the same thieves at the same shops.
- The limits are ours, set on invented history. Honest groups that look like a pattern exist (a family passing on rent, a treasurer). That is why
  transfers wait for a person and are never refused for it.
