# 0031. Shadow testing of new versions

Status: accepted (2027-01-01)

## Sources

- **Twitter's Diffy**, described in [Diffy: Testing services without writing
  tests](https://blog.x.com/engineering/en_us/a/2015/diffy-testing-services-without-writing-tests) (3 September 2015). It sends
  live requests to the old and the new version at once and compares the responses, and it calls the old version twice to identify
  differences that are only noise. Comparing two running versions on the same real requests is their idea.
- **GitHub's [Scientist](https://github.com/github/scientist)**, a Ruby library that runs an old and a new piece of code side by
  side and reports when they disagree. The terms control and experiment, and the rule that the experiment never reaches the
  customer, come from there.
- **Stripe's [Online migrations at scale](https://stripe.com/blog/online-migrations)** by Jacqueline Xu (2 February 2017). They
  compared the old and new way of reading subscriptions in production, with Scientist, and only switched when everything matched.
  This design does the same.

None of the three describes how to do this for calls that move money. That part is our own design and the main subject of this
page.

## Context

Tests cover only the cases somebody thought of. Real requests are more varied, and a new version of core can respond differently
without any test failing: a fee rounded the other way, an error code renamed, a list in another order, an event never written.

Other methods detect such faults only after some customers are affected. A canary release limits how many. For money, faults
should be found before the first customer is affected.

The difficulty is that most calls to core change data. A payment cannot be replayed on the same database, because the second time
it is already paid. Two databases assign different ids to the same new order. And the copies must never trigger a real payment.

## Decision

`deploy/shadow/try.sh NEW_IMAGE` tests a new version with the live requests of the running one.

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/shadow-dark.svg"><img src="../images/shadow-light.svg" width="100%" alt="Shadow testing. Customers call the running core, which also records requests and responses in memory. The database is copied twice at the same timestamp. The running version and the new one then replay the same requests, each on its own copy, in an isolated network. Every response is compared, then every table. The result is ready, not ready, or no result, and only ready allows a release to continue. All 22 bugs injected into new versions were found."></picture>

**Recording.** Core records requests and responses in memory, and only while a trial reads them. It never waits for the reader:
when the 64 MB buffer is full it drops calls and counts them, and a trial with dropped calls gives no result. Recording stops if
nothing is read for ten seconds. The recording contains personal data, so it can only be read with a dedicated token
(`CORE_TOKEN_SHADOW`), it includes the caller's identity but never its token, and it is never written to disk.

**Two copies.** A snapshot of the database at one timestamp is copied, without downtime, into two temporary in-memory databases.
The new version's migrations run on one of them, so they are also tested on real data. All requests after that timestamp are
replayed on both.

**The new version is compared with the old version, not with the original response.** Other processes also write to the real
database, and time passes. Both copies miss the same changes, so any remaining difference between the two responses comes from the
code. The trial also measures how often the old version reproduces the original response. Below 50% there is no result, because
the copies then differ too much from production.

**ID mapping.** Ids, tokens and codes are random, so they are mapped one to one: if order `3f2` on one side is `a91` on the other,
it has to be `a91` everywhere from then on. An id that existed before the snapshot, or that a customer has seen, must be identical
on both sides. So a new version that returns another customer's order is detected, while new ids for new orders are accepted.
Error codes, states, names and amounts must be equal, and times must match within five seconds.

**Request ordering.** Calls that refer to the same order, wallet or shop are replayed in their original order on both copies. A
refund refers only to its order, so the wallet and shop are looked up from earlier calls. A change to data older than the
recording, or to all shops at once, runs exclusively. All other calls run concurrently. A nightly job with a time limit runs to
completion, because two copies would never stop at the same point. A read that differs is repeated with nothing else running,
since unrelated concurrent calls may have changed its totals. A call that changes data is never repeated.

**State comparison.** After the replay the two databases are compared: the number of rows in each table, the sums of its amounts,
the number of rows in each state, the contents of the stored events, and the balance of every account. A response can be correct
while the event that sends the receipt was never written.

**The result** is one of three. READY: at least 300 responses of 10 kinds, 30 of them to calls that change data, and no
difference. NOT READY: any difference, a ledger that does not balance, or a slower call: at least 50% and 10 ms slower in four of
five pairs, and again when repeated on its own. NO VERDICT: anything else, which also blocks the release. Intended differences are
documented with a reason in `deploy/shadow/expected.yml` and listed in the report.

**The release depends on the result.** `deploy/oracle/box/release.sh` runs the trial after building the new core and before
running the migrations. If the responses differ, the release stops there and customers never reach the new version.

## Isolation

The copies run on a Docker network without external access. They use tokens created for this one trial, so production services
cannot call them and they cannot call production services. Their changefeeds are cancelled, so no event reaches Kafka and no
receipt is sent. Core never calls Stripe or a bank itself: the orchestrator does, and it is not part of a trial. Everything is
deleted at the end, even if a trial is interrupted.

## Not chosen

- **Scientist itself.** It is the right tool for read-only code inside one Ruby program, for example a rewritten report. Its own
  README says that it is ["only safe for wrapping methods that aren't changing data"](https://github.com/github/scientist#readme).
  Here most important calls change data, and a new version also includes new gems, settings and migrations, which only a complete
  second core can test.
- **Mirroring live requests to both versions.** The customer would wait for the slower version, or be affected by a fault in the
  mirroring. Recording has no noticeable cost for them.
- **Running the new version's changes in a transaction that is rolled back.** Many faults appear only on commit: conflicts,
  constraints, events and the state seen by the next call.
- **Detecting noisy fields automatically,** as Diffy does from a third copy. For money it is safer to list the few random fields
  explicitly, because automatic detection can hide a rare fault.

## Consequences

- **It only covers requests made during the trial.** A fault in a feature that nobody uses for three minutes is not detected.
  Tests and canary releases cover that. The report lists every kind of call that was replayed.
- It compares core. Changes to the website, edge_api or a worker need other tests.
- Two copies need memory for twice the database. That is acceptable up to a few gigabytes. The ledger with 202 million lines would
  need a disk and an hour, or a trial with a subset of shops.
- Copies run on the same machine with a lower CPU priority than everything that serves customers.
- Responses that depend on input from outside core, such as Stripe events, can be the same "not found" on both sides. That is why
  the report includes how often the original response was reproduced.
- A trial uses customers' data. The copies are protected like the original and exist only for minutes.
