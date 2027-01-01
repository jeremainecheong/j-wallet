# 0023. Tamper-evident ledger log

Status: accepted (2026-12-30)

## Context

The ledger is never edited: the database refuses it, and a mistake is put right by a new journal. But that is our promise about our
own database. Whoever has full rights on it can change an amount, keep both sides adding up to zero, and no check of ours would see it,
because every check reads the books as they are now.

The idea to go further came from Stripe's
[Ledger: Stripe's system for tracking and validating money movement](https://stripe.dev/blog/ledger-stripe-system-for-tracking-and-validating-money-movement) by Ilya Ganelin.
"At its core, Ledger is an immutable log of events", in which transactions "cannot be deleted or modified", and its quality is measured:
is everything in it, and how soon? Both are here too. What the post does not describe, and this adds, is proof: a customer or a shop can
check on their own device that a payment is in the log and that the log was never rewritten, without believing us.

## Decision

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/sealed-dark.svg"><img src="../images/sealed-light.svg" width="100%" alt="The tamper-evident ledger log. Core commits a payment to the ledger; the payment path is unchanged. A changefeed tells a separate process, core-ledger-log, which hashes the journal and its postings and appends the result as the next leaf of a Merkle tree. Each batch ends in a signed checkpoint: the size and the root hash. The proof that a payment is in the tree is the list of sibling hashes up to the root: three for eight entries, twenty for a million. Three parties verify the log: the nightly check in Python recomputes every hash from the ledger, a customer's device stores the last checkpoint and checks that the log is append-only, and a public log can keep a copy."></picture>

Every journal becomes a leaf of a Merkle tree that only grows, built as Certificate Transparency logs are
([RFC 9162](https://www.rfc-editor.org/rfc/rfc9162.html)). After each batch the size and the root are signed as a
[checkpoint](https://c2sp.org/tlog-checkpoint). Two short proofs follow from that:

- **It is in there.** The hashes beside one entry's way to the root: 20 of them among a million entries.
- **It only grew.** The hashes that show the first *n* entries of today's log are exactly the log somebody saw at size *n*.

**Payments do not take part.** A process of its own, `core-ledger-log` ([`packs/ledger_log`](../../ruby/core/packs/ledger_log)), hears of new
journals from the database's changefeed. A payment writes nothing more than before, and there is no new index on the ledger. The process runs
at the lowest priority, so when everything is busy it is sealing that waits. When it is down, payments go on and sealing catches up. Once a
day it also walks through all journals, in case the feed ever lost one.

**Three programs that share no code** work the hashes out: Ruby seals, Python checks the whole log every night, TypeScript checks receipts in
the browser. [One file of examples](../../test/ledger_log/vectors.json) holds them to the same formats. A fourth,
[`check-receipt.py`](../../web/public/check-receipt.py), is a single file without dependencies for people who do not want to trust our pages.

**Receipts show only the reader's side.** Each line of a journal has a salted hash of its own, so a receipt gives some lines as text and the
others as hashes. The payer sees what left their wallet or card, the shop what it got and what we charged, and neither sees the other's
account. The log names nobody: ids only, and no names or emails. Deleting a person therefore leaves it whole.

**The device remembers.** After each check it keeps the newest checkpoint and next time asks for proof that the log still begins with it. A
checkpoint can also go to [Rekor](https://docs.sigstore.dev/logging/overview/), Sigstore's free public log, every hour. That is off until
`LEDGER_LOG_PUBLISH=rekor` is set, because nothing can be taken back from there.

**Starting again is public.** After a restore to an earlier moment, or with a new signing key, a log cannot go on. A new one starts under a new
name with a reason that everybody sees at `/books`. A device accepts a new log only if there is one.

## What it does not do

- It does not stop a change. It makes one show, to whoever looked before. `make tamper-drill` tries [ten of them](../scorecard.md#tamper-detection).
- It does not say that an entry is right. A false payment that core itself wrote is sealed like any other. That is what the hourly check of
  the balances, and the comparison with Stripe, are for.
- Whoever has the database and the signing key can write a new past and sign it. The nightly check then finds nothing. Every device
  that looked before does, and so does the public log if it is on. Somebody who never looked cannot know.
- Between a payment and its seal lie [one to five seconds](../scorecard.md#tamper-detection). In that time it can still be changed unseen, and until somebody looks or
  a checkpoint is published there is nobody to contradict us.
- The check in the browser is code that we serve. `check-receipt.py` is not, once it has been read and saved.

## Not chosen

- **A hash in each journal of the one before it.** Every payment would wait for the last, and proving one entry would take the whole chain.
- **A blockchain.** Nobody here needs to agree on who may write. They need to see if the writer changed something.
- **Sealing in the payment's transaction.** One counter for all payments is a queue. A second's delay costs nobody anything.
- **A database that keeps its own hashes, such as immudb or Amazon QLDB** (which was closed in 2025). It would be a second store that has to agree
  with the ledger, or a move of all of it.

## Consequences

- One more process, one key (`LEDGER_LOG_KEY`, given only to it) and about 170 bytes for each journal.
- Alerts: `LedgerHistoryChanged` wakes somebody, `LedgerLogBehind` says that sealing stopped ([runbook](../runbooks/ledger.md)).
- Anybody who changes a journal by hand, for whatever good reason, will be found. Post a correcting journal instead.

## Formats

These never change for a log that exists; a new one gets a new name.

| | |
| --- | --- |
| Journal | `jwallet-journal-v1`, id, kind, reference type, reference id, the journal it reverses or `-`, time in microseconds; each followed by a line break |
| Posting | `jwallet-posting-v1`, id, account, owner type, owner id or `-`, purpose, amount in cents, currency; ordered by id |
| Salt of part *n* | HMAC-SHA256 with the entry's 32 random bytes over `part n` |
| Part | SHA-256 of its salt and its text |
| Leaf, node | SHA-256 of `0x00` and all parts, SHA-256 of `0x01`, left and right |
| Checkpoint | Name, size and root in base64, then a [signed note](https://c2sp.org/signed-note) with ECDSA P-256 over them |
| Receipt | `jwallet-receipt-v1`, a JSON file: the parts, place and path of each entry, the checkpoint and the public key |
