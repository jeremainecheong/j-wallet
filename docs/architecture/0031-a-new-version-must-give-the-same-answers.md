# 0031. A new version must give the same answers before it takes over

Status: accepted (2027-01-01)

## Where this comes from

- **Twitter's Diffy**, described in [Diffy: Testing services without writing
  tests](https://blog.x.com/engineering/en_us/a/2015/diffy-testing-services-without-writing-tests) (3 September 2015). It sends the
  requests of the running service to the old and the new version at once and compares the answers, and it asks the old version twice to
  learn which differences mean nothing. Comparing two running versions on the same real requests is their idea.
- **GitHub's [Scientist](https://github.com/github/scientist)**, a Ruby library that runs an old and a new piece of code side by side and
  reports when they disagree. Calling the running version the control, and never letting the experiment reach the customer, is from there.
- **Stripe's [Online migrations at scale](https://stripe.com/blog/online-migrations)** by Jacqueline Xu (2 February 2017). They compared
  the old and new way of reading subscriptions in production, with Scientist, and only switched when everything matched. So do we.

None of the three tells how to do it for calls that move money. That part is ours, and most of this page is about it.

## Context

Tests check what somebody thought of. What customers really ask is stranger, and a new version of core can answer it differently without
any test noticing: a fee rounded the other way, an error code renamed, a list in another order, an event never written.

The usual ways to find out let some customers be the first to know. A gradual release limits how many. For money we want to know before
the first one.

Most calls to core change something, and that is what makes it hard. A payment cannot be asked twice of the same database: the second
time it is already paid. Two databases give the same new order two different ids. And the copies must never pay anybody.

## Decision

`deploy/shadow/try.sh NEW_IMAGE` tries a new version on what the running one is being asked at that moment.

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/shadow-dark.svg"><img src="../images/shadow-light.svg" width="100%" alt="Trying a new version first. Customers ask the running core, which also notes requests and answers on a tape in memory. The database is copied twice, as of one moment. The running version and the new one are then asked the same things, each on its own copy, in a network without a way out. Every answer is compared, then every table. The verdict is ready, not ready, or none, and only ready lets a release go on. All 22 mistakes that were hidden in new versions were found."></picture>

**A tape.** Core notes what it is asked and what it answers, in memory, and only while somebody reads it. It never waits for the reader:
when 64 MB are full it leaves calls out and says how many, and a trial with a gap gives no verdict. Nobody reading for ten seconds ends the
recording. The tape has personal data in it, so it has a caller of its own (`CORE_TOKEN_SHADOW`), it says who asked but never with which
token, and it touches no disk.

**Two copies.** The database is copied as it was at one moment, without stopping anything, into two throwaway databases in memory. The new
version's migrations run on one, so they are tried on real data too. Everything asked after that moment is asked again on both.

**Old against new, not new against the customer's answer.** Other processes also write to the real database, and time passes. A copy misses
the same things on both sides, so what is left between the two answers comes from the code. How often the old version gives its customer's
own answer again is measured as well, and below 50% there is no verdict, because then the copies are too unlike the real thing.

**Ids stand for things.** Ids, tokens and codes are random, so they are matched one to one: when order `3f2` here is `a91` there, it has to be
`a91` everywhere from then on. An id from before the copy, or that a customer has seen, must be the very same on both sides. So a new
version that answers with somebody else's order is caught, and one with new ids for new orders is not. Error codes, states, names and
amounts must simply be equal, and times within five seconds.

**The order things happened in.** Calls that name the same order, wallet or shop run one after another as they did for real, on both copies
alike. A refund names only its order, so we remember from earlier calls which wallet paid it and at which shop. A change to something older
than the tape, or to everybody at once, runs alone. Everything else runs side by side. A nightly job that stops after so many seconds is let
through to its end, because two copies never stop at the same place. A read that differs is asked again with nothing else running, since something unrelated may have
changed what it adds up. A call that changes something never gets a second chance.

**The books last.** Afterwards the two databases are compared: how many rows each table has, what its amounts add up to, how many rows are
in each state, what the stored events say, and the balance of every account. An answer can be right while the event that sends the receipt
was never written.

**The verdict** is one of three. READY: at least 300 answers of 10 kinds, 30 of them to calls that change something, and no difference.
NOT READY: anything differed, the books do not balance, or a call became slower: half as slow again and by 10 ms, in four of five pairs, and still so when asked again
alone. NO VERDICT: anything else,
and that does not let a version through either. Differences that are meant are written down with a reason in `deploy/shadow/expected.yml`,
and are listed in the report.

**A release waits for it.** `deploy/oracle/box/release.sh` tries the new core after building it and before the migrations run. If the answers
differ, the release ends there and customers never meet the new version.

## Nothing can get out

The copies are on a Docker network without a way out. They have tokens made for this one trial, so nothing that runs can call them and they
can call nothing that runs. Their change feeds are cancelled, so no event reaches Kafka and no receipt is sent. Core itself never talks
to Stripe or to a bank: the orchestrator does, and it is not part of a trial. Everything is deleted at the end, also when a trial is
interrupted.

## Not chosen

- **Scientist itself.** It is the right tool inside one Ruby program for code that only reads, and a good choice for the next rewrite of a
  report. Its own README says that it is ["only safe for wrapping methods that aren't changing
  data"](https://github.com/github/scientist#readme). Here most of what matters changes data, and a new version also means new
  gems, settings and migrations, which only a whole second core has.
- **Sending customers' requests to both versions as they arrive.** The customer would wait for the slower one, or suffer from a fault in
  what copies the requests. The tape costs them nothing they can notice.
- **Running the new version's changes in a transaction that is undone.** Half of what can go wrong is in committing: conflicts, constraints,
  events and what the next call then sees.
- **Learning which fields are noise,** as Diffy does from a third copy. With money we would rather name the few random fields ourselves.
  Noise that is learned can hide a mistake that is rare.

## Consequences

- **It only sees what is asked during a trial.** A mistake in something nobody does for three minutes goes unnoticed. Tests and a gradual
  release are for that. The report lists every kind of call it did see.
- It compares core. A change to the website, to edge_api or to a worker needs something else.
- Two copies need memory for the database twice. Up to a few gigabytes that is no trouble. The books of 202 million lines would need a disk
  and an hour, or a trial on some shops only.
- Copies are made on the same machine, below everything that serves customers when processor time runs short.
- Answers that depend on something outside core's calls, such as Stripe's news, can be the same "not found" on both sides. That is why
  faithfulness is part of the report.
- A trial on somebody else's traffic is a trial on their data. The copies are as private as the original and live for minutes.
