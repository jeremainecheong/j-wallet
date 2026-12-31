# 0032. Reports come from ClickHouse, exact to the second

Status: accepted (2026-12-31). Changes one point of [0022](0022-reports-are-sums-of-the-ledger.md), which turned a reporting database down.

## Context

Stored days made reports quick for almost every shop. For the biggest shop in the
[books with years of business](../scorecard.md#with-years-of-business-in-the-books) they were not enough: eight people asking for its month at
once waited 3.2 seconds, because the hour that is not over and part of the month before are added up while they wait, by the same
database that takes the payments.

CockroachDB keeps a row together and copies it safely. ClickHouse keeps a column together, which is what adding up a million rows needs.
0022 turned such a database down for one reason above all: "figures would trail behind the sale the owner is looking at". So the
condition for using one was that they do not.

## Decision

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/exact-dark.svg"><img src="../images/exact-light.svg" width="100%" alt="How a report from ClickHouse is exact although ClickHouse is seconds behind. Core commits sales to CockroachDB. A changefeed sends the id of every journal to Kafka, and from time to time says that everything up to a moment has been sent. The reports feed reads what those journals did from the ledger, writes it to ClickHouse, and then notes the moment. A report takes everything committed up to that moment from ClickHouse, and the seconds after it from the ledger, so no sale is missing and none counts twice. An audit compares each shop&#x27;s rows with the ledger&#x27;s balances, and the stored days in CockroachDB answer when ClickHouse cannot."></picture>

**One moment divides the work.** CockroachDB stamps each row with the time it was committed, and a changefeed says from time to time
"everything up to this time has been sent". A report takes what was committed up to that moment from ClickHouse, and what was committed after
it from the ledger. Every journal is on exactly one side of the line. So a report has the sale made a second ago,
although ClickHouse has not heard of it, and never has a sale twice.

**A message only names a journal.** A changefeed on `ledger.journals` sends ids to Kafka. `core-reports-feed` reads what those journals did from the
ledger, with the same SQL the stored days are made with, and writes that to ClickHouse. A message that comes twice, late or out of order
therefore does no harm: the same row is written again, and rows with one key count once.

**Rows first, position second.** How far the feed has read is kept in CockroachDB, not in Kafka, and is written after ClickHouse has the
rows on its disk. Whatever dies in between is done again.

**Two ways of knowing.** `Audit` goes through the shops in turn and holds what ClickHouse adds up to against the ledger's balances, both as they
were at the same moment. A shop that is off by a cent is taken out, emptied and loaded again. A statement
that would not add up is not shown but asked of the ledger.

**Nobody waits for it.** When ClickHouse is away, slow (3 seconds), more than two minutes behind, or has not got the shop yet, the stored
days answer, as before. Core leaves it alone for five seconds after a failure. Paying never touches any of this.

**It can be thrown away.** Each start has tables of its own. If messages are gone, the tables are, or a new version counts differently,
the feed makes new tables and loads every shop from the ledger as it was at one moment (`AS OF SYSTEM TIME`). Shops
whose reports were read in the last day come first, at the usual priority. The others wait for a quiet database.

## How we know

- Every example in `reports_spec.rb` asks both databases every kind of question, and they must say the same.
- `make reports-drill` kills the feed, ClickHouse and Kafka, cancels the changefeed and drops the tables while customers pay. A judge knows
  which sales were confirmed before each report was asked for and which had begun when it came: the report must have all of the first and nothing
  beyond the second.
- Three mistakes were put in on purpose: leaving out the last seconds, ignoring the dividing moment, and a feed that drops one
  journal in ten. The judge noticed each.
- The drill's first version found a real one: a shop being repaired could be loaded before its old rows were gone, and lost the new
  rows with them.

What it brought is in the [scorecard](../scorecard.md#reports-from-clickhouse).

## Where the ideas come from

Adding a slow, complete part and a fast, recent one together when somebody asks is Nathan Marz's
[lambda architecture](https://en.wikipedia.org/wiki/Lambda_architecture). Jay Kreps
[pointed out its weak spot](https://www.oreilly.com/radar/questioning-the-lambda-architecture/): two programs that must agree. Here both parts are
the same SQL over the same ledger. The dividing moment is CockroachDB's
[resolved timestamp](https://www.cockroachlabs.com/docs/v26.1/changefeed-messages).

## Not chosen

- **Reading the events we already publish.** They exist for shops and people. Some journals have none, and an event says what happened, not
  which of a shop's balances it changed.
- **ClickHouse reading Kafka by itself.** It writes what the messages say, and ours only name a journal. We would also have to work out
  from its side up to which moment it is complete, which is the one thing an exact report depends on.
- **Only ClickHouse, a few seconds behind.** Simpler, and wrong whenever an owner looks for the sale just made.
- **Taking the stored days away.** They are what answers when ClickHouse cannot, and a second opinion on every figure.

## Consequences

- One more server to run: about 110 MB of memory at rest, at most 1.5 GB.
- A migration that writes to all rows of `ledger.postings` gives them a new time of commit. Run `reports-feed start-over` after one, and after
  [restoring the database](../runbooks/restore-the-database.md#the-reports-copy).
- A shop that another cluster looks after gets its reports from the stored days, because copied journals arrive under their old time.
- One feed is enough. Two do no harm: each writes the same rows, and a position never goes back.
- No gain for a year of finished days: the stored days were already added up. The gain is in what a busy shop sold in the last hours.
- Raise `Analytics::VERSION` when a row changes its meaning. The versions fill separate tables, so a release can be undone.
- [Trying a new version](0031-a-new-version-must-give-the-same-answers.md) compares reports from the stored days only: its private copies of the
  books have no ClickHouse. What is read from ClickHouse is checked by `make reports-drill` and by the feed's own comparison every 30 seconds.
