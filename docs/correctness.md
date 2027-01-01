# Is the money ever wrong?

Ordinary tests only cover the cases we thought of. This page is about finding the ones we did not think of. It says what was proven, what was only
tested, and what was neither. We borrowed two ideas, with thanks: checking a design in every state it can reach, with
[TLA+](https://lamport.azurewebsites.net/tla/tla.html), and breaking a real cluster while recording what every client was
told, as [Jepsen](https://jepsen.io) does. The questions we ask come from two Stripe posts, [credited below](#what-came-from-stripe).

<picture><source media="(prefers-color-scheme: dark)" srcset="images/proving-dark.svg"><img src="images/proving-light.svg" width="100%" alt="How the money rules are checked. Proven: five kinds of TLA+ model go through every order of events in a small world, the largest 2,419,427 states, and 21 mistakes made on purpose are all found. Tested: 24 clients move money between a few wallets while database servers, copies of core, the network and clocks are broken at random; a judge replays everything in the database&#x27;s own order. 65 breakages, 5,525 confirmed, none wrong. Watched: every cent on its way belongs to an open payout, refund, hold or dispute, or an alert is raised."></picture>

| | What it covers | Result | Repeat it |
| --- | --- | --- | --- |
| **Proven**, for the design | Every order of events in a small world: 2 or 3 requests, two wallets, lost and doubled messages, crashes | 8 models hold, the largest in all 2,419,427 states | `make prove` |
| **Tested**, on the real system | Three databases and two copies of core, broken at random while 24 clients move money | 65 breakages in 10 minutes: 5,525 confirmed payments, transfers and refunds, none lost, doubled or out of order | `make copies torture` |
| **Watched**, all the time | Every cent on its way belongs to an open payout, refund, hold or dispute | An alert if one does not | `monitoring.clearing` |

## The design, checked in every state

[`proofs/`](../proofs) describes the money rules in TLA+, a language for describing how a system behaves. Each database transaction or message is one step. The checker, TLC,
then tries every order in which those steps can happen.

| Model | What can go wrong in it | What always holds |
| --- | --- | --- |
| [Requests](../proofs/Requests.tla): transfers, payments, refunds | Copies of a request arrive late, twice or never; core dies between any two steps | Money is only moved. No wallet goes below zero. A request moves money at most once. Yes is true, and **no is final**. An order is paid once and never refunded beyond that. Whoever keeps asking gets an answer |
| [Card payments](../proofs/CardPayments.tla) | Stripe answers late or not at all, webhooks come in any order, the customer tries a second card or the wallet | The customer pays once |
| [Payouts](../proofs/Payouts.tla) | Lost answers, lost workflows, a Stripe key that stops working, banks that send money back | The shop is never paid twice, and money goes back to its balance only if it is not on its way to the bank |
| [Batches](../proofs/Batches.tla): many payments in one transaction | Several leaders at once, commits nobody hears of, a batch cut in halves of which one fails, the one by one path beside them | The same as Requests |
| [Moves](../proofs/Moves.tla): a shop changes databases | The mover dies at any step, or sleeps through somebody else's switch; several payments undo one switch at once | At most one side takes money, and that side has every payment. A shop that was closed opens again |

**A model that never fails proves little,** so we also put in 21 mistakes on purpose. Examples are a key stored after the money
moved, a refusal that was not saved, and a balance read without a lock. TLC finds every one and prints the shortest sequence of events that leads to it.

**What this does not prove.** The proof is about the design, not about the Ruby code that implements it. It covers the small world completely, but
says nothing certain about a larger one. It also assumes that a transaction happens all at once, and that Stripe works as its documentation
says.

## The real system, while we break it

`make torture` uses a few wallets with very little money in them, so that all clients compete for the same money. They make transfers, pay for the
same order at once, refund the same payment at once, and keep reading their balances. Some clients hang up after 5 ms.
Copies of requests arrive seconds after the original was finished. Meanwhile, one thing after another is broken:

- a copy of core is killed, or frozen and woken up later
- a database server is killed, frozen, cut off from the others, deaf to one of them, or out of core's reach
- a database server's clock is wrong by up to 350 ms, which CockroachDB must bear, or jumps by up to 5 seconds, when it has to stop itself

Then [a judge](../python/packages/jwallet_loadgen/src/jwallet_loadgen/verdict.py) reads what every client saw and what the
database committed. It checks that:

- nothing confirmed is missing, nothing refused went through, nothing moved twice, and all copies of a request got one answer
- replayed in the database's own order, no wallet goes below zero and the last balance is the right one
- that order matches real time, and every balance that was read was true at some moment while the reader waited

Together that is called strict serializability, for each account. Finding such an order is a hard problem in general. Here the
database gives us its own order, so checking takes only seconds, however long the run was.

Five runs of two minutes on 2026-12-30, on one cloud machine (4 vCPU, 16 GB) that ran everything. `--seeds 11,12,13,14,15` picks the
same kinds of breakage in the same order again, though never the same run to the millisecond.

| | |
| --- | ---: |
| Things broken | 65: 21 times a server cut off from something, 14 a wrong clock, 13 killed, 17 frozen |
| Confirmed, and in the books exactly once | 5,525 |
| Refused, and never went through later | 31,812 |
| Never answered; the books show which of them happened | 112, of which 13 went through |
| Answers to copies of a request, all the same as the first | 43,284 |
| Balances read, each true at some moment while the reader waited | 18,883 |
| Lost, doubled, out of order or untrue | **0** |

It is intended that most requests are refused. With so little money, every wallet is close to zero, which is where mistakes are most likely.

**Payments that share a transaction.** Payments that arrive together are now made in one transaction, which is faster but can also go wrong in
new ways. So we ran the test again on that version with 120 clients who mostly pay (`RUSH=1`): three runs of two
minutes with everything breaking (seeds 31, 32, 33), and one with nothing but wrong clocks (seed 36). 47 things broke. 7,797 requests
were confirmed, 3,509 of them in a transaction shared with others, up to 22 in one. None was lost, doubled or out of order. The
database never refused a group because of one payment in it: that case is covered by the model and by core's own tests.

**Three regions.** The same test on [a database spread over three simulated regions](architecture/0035-losing-a-region-loses-nothing.md)
adds whole regions that are lost, cut off, or deaf to one other region (`make regions-torture`). Four runs of 90 to 120 seconds on
2026-12-31 (seeds 11 to 14, the last with `RUSH=1`): 27 things broke, 13 of them a region lost or cut off. 3,187 requests were
confirmed and 4,918 refused. None was lost, doubled, out of order or untrue.

One wrong clock can still stop everything for a while. In the run with only clocks, a second database server stopped itself besides the
one whose clock was wrong, and for 38 seconds, until both were started again, almost nobody got an answer. Nobody got a wrong one.

**Would it notice?** Seven mistakes were put into the real core, one at a time (`make torture-mistakes`): the key stored after
the money moved, a refusal not written down, balances a second old, balances written back without a lock, and for payments
that share a transaction, everybody checked against the same balance, answers handed to the wrong people, and keys forgotten. All seven
were caught within a 12 second run. The judge itself is tested with 14 kinds of planted errors.

**What this does not prove.** A clean run means that nothing went wrong in that run. Everything ran on one machine. It covers
wallet money; cards, payouts and Stripe are covered by the models and by [other tests](../test/README.md). CockroachDB promises
a little less between payments that share no account: two of them may be recorded in the other order. No balance can be wrong because
of it, and the judge counts how often it happens (never, in these runs).

## What it found

**A payout was given back although it had been sent.** Suppose Stripe receives a transfer, but its answer is lost. We ask again, but our Stripe
key has stopped working in the meantime, so Stripe says "not allowed". Our code took that to mean that nothing was sent and gave the money
back to the shop, which would then have had it twice. It takes a lost answer and a key that stops working within the same few
minutes, so it is a case that is easy to miss when writing tests. We found it while writing the payout model, which has to state what every answer
really means. "Not allowed" says nothing about the first try, so now the payout waits, and is looked up again once the key works.
This never happened in practice, because jwallet has only run on test money.

**"Give up" where "try again" was right.** While a database server's clock was wrong, the others refused what it sent, and core
passed that on as an unknown error, on which callers give up. No money was wrong, but people would have seen a failure instead of a
short wait. The first run with a broken clock showed it. Core now says "try again".

**One frozen copy of core kept others waiting.** A copy that hangs in the middle of a payment still holds the lock on that wallet and
that shop, and nothing took the lock away for as long as it hung. With three regions and a frozen core, five requests were answered in
18 seconds. No answer was wrong. The database now ends a transaction whose program has said nothing for 5 seconds. If that
program wakes up, it is told so and runs the request again.

**An older one, for comparison.** Until PR 118 a transfer could go through after its sender was told no
([scorecard](scorecard.md#accuracy)). Random testing found it then. Put back into the model, TLC finds it in 7 steps and 1 second.

## The ledger engine, in simulated worlds

[Our own ledger engine](architecture/0029-a-ledger-engine-of-our-own.md) runs beside the ledger and carries no money. We built it to learn how far testing can go when a program is designed for it from the start. Its code never
reads the time, a file or the network directly. It is given them from outside. So a simulator can replace them with simulated ones, in which one number, the seed, decides
everything: when the power goes and which blocks of a half finished write survive, what goes bad on the disk, which messages are lost, doubled, damaged or late, and when the clock jumps. In most worlds there are two machines, and one of them may be lost for good. The same seed always gives the same
sequence of events. [FoundationDB](https://apple.github.io/foundationdb/testing.html) has tested its database that way for more than ten years, and [TigerBeetle](https://docs.tigerbeetle.com/) its ledger.

Afterwards a judge works out the books a second time, in the simplest possible way, from what the customers asked for. It then compares: every answer anybody got, in an order that fits when it was
asked and answered; every balance, no wallet below zero, all of it adding up to nothing; every confirmed journal still there, once; and whether everybody got an answer once the trouble was over.

**200,400 worlds in half an hour on 4 processors, with 96 million journals, 358,246 power cuts and 261,523 kills: none wrong.** (1 January 2027.) `make engine-simulate MINUTES=30`

**Would it notice?** `make engine-mistakes` puts 21 mistakes into the engine, one at a time: answering before the disk has it, starting without syncing again what was read, cutting a log short at a bad record, forgetting refusals. It noticed all 21, sixteen of them within 33 worlds,
the others in the 101st, 146th, 336th, 1,852nd and 2,589th.

**What it found while the engine was being written:**

- The copy on the other machine was given the newest record before it was certain. After a power cut the engine rightly dropped that record and went on differently, and the copy no longer agreed. It now gets a record only once another follows it.
- The same again, after a start: there the engine still took the last record it had read for certain. It needs a start, a power cut within milliseconds and a bad block in just that record, and it turned up
  after some 20,000 worlds of a run that was meant to be the last. It is now one of the 21 mistakes, and the made-up worlds have more such moments.
- After a start, somebody who asked for a balance heard the right balance, but "as of record 29", and record 29 was an empty one. When it went bad and was dropped, the next reader heard "as of record 28".
  No money was wrong, but time seemed to run backwards. That took 207,574 worlds. The judge now looks at this number at the end of every world, and would notice in the first.
- The copy read past a record it could not read and went on with the next file.
- The second machine made one loss possible that it was there to prevent. A copy with a damaged record asked for it again, and that question said that its log ended there. If the engine had lost its newest record at just that moment, it believed
  that it had everything, and wrote another record in its place. 7 of 191,000 worlds went wrong that way. A damaged copy now says that this is not its end, and it is one of the 21 mistakes too.
- The checksum left out the empty space at the end of a record, so damage there was copied as if it were right.

**It also showed that we were wrong about one thing.** The one loss a single log cannot notice is its very last record going bad with nothing after it. We had written that this takes damage within 5 milliseconds. Two worlds in 74,300 showed
that the record is at risk for as long as the engine stays stopped. So the engine [now has a partner](architecture/0029-a-ledger-engine-of-our-own.md#decision): nothing is confirmed before a second machine has it on disk too.

**That loss is gone.** The simulator used to leave the last record alone on purpose. With two machines nothing is spared any more: it damages any block on either, above all the newest, and burns down whole machines, one fault at a time. In the run above
37,999 times the start found that the engine had lost a record that only its copy still knew of, and 48,038 machines were lost with their disks. No confirmed payment was. When we make the engine confirm without waiting, it is noticed in the 28th world.
The three worlds in ten where the engine is alone still leave that record out, because there the loss is real.

**What this does not prove.** It covers the engine's rules, its log, its copy and its client. The threads, sockets and the real disk are only tested by `make engine-drill`, which kills the real program again and again, and no real power cut was tried. The simulator's
disk fails in the ways that we believe real disks fail.

## What came from Stripe

- **[Because nobody likes being charged twice](https://stripe.dev/blog/because-nobody-likes-being-charged-twice)**, by Ben Smith, and
  [Designing robust and predictable APIs with idempotency](https://stripe.com/blog/idempotency), by Brandur Leach: every request
  that moves money carries a key, so it can be sent again until there is an answer. What we do differently: the key is saved in the
  same transaction as the money, so there is no moment with one and without the other. A refusal is kept as firmly as a success. Keys
  are kept for 30 days, not one. And we check the promise by machine, in the model and on the real system.
- **[Ledger](https://stripe.dev/blog/ledger-stripe-system-for-tracking-and-validating-money-movement)**: Stripe's books can explain more than 99.9999% of
  their money, by watching accounts that should empty again. Ours are one database, far smaller, and the open payouts, refunds, holds,
  disputes and bank top-ups change in the same transactions as the books. So [the two have to agree](../db/migrations/0470_clearing.sql) to the cent at every
  moment, shop by shop, and [one alert](runbooks/ledger.md#unexplainedmoney) says when they do not.
