# 0023. Tamper-evident ledger log

Status: accepted (2026-12-30)

## Context

The ledger is immutable: the database rejects edits, and mistakes are corrected by a new journal. But this protection depends on
our own database. Someone with full rights on it can change an amount and keep both sides balanced, and no existing check would
detect it, because every check reads the current state of the ledger.

The approach is inspired by Stripe's [Ledger: Stripe's system for tracking and validating money
movement](https://stripe.dev/blog/ledger-stripe-system-for-tracking-and-validating-money-movement) by Ilya Ganelin. "At its core,
Ledger is an immutable log of events", in which transactions "cannot be deleted or modified", and its quality is measured by
completeness and timeliness. Both apply here too. This design adds something the post does not describe, a proof: a customer or a
shop can verify on their own device that a payment is in the log and that the log was never rewritten, without trusting us.

## Decision

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/sealed-dark.svg"><img src="../images/sealed-light.svg" width="100%" alt="The tamper-evident ledger log. Core commits a payment to the ledger; the payment path is unchanged. A changefeed tells a separate process, core-ledger-log, which hashes the journal and its postings and appends the result as the next leaf of a Merkle tree. Each batch ends in a signed checkpoint: the size and the root hash. The proof that a payment is in the tree is the list of sibling hashes up to the root: three for eight entries, twenty for a million. Three parties verify the log: the nightly check in Python recomputes every hash from the ledger, a customer's device stores the last checkpoint and checks that the log is append-only, and a public log can keep a copy."></picture>

Every journal becomes a leaf of an append-only Merkle tree, built like Certificate Transparency logs ([RFC
9162](https://www.rfc-editor.org/rfc/rfc9162.html)). After each batch the size and the root are signed as a
[checkpoint](https://c2sp.org/tlog-checkpoint). This allows two short proofs:

- **Inclusion proof.** The sibling hashes on the path from one entry to the root: 20 of them for a million entries.
- **Consistency proof.** The hashes that show that the first *n* entries of today's log are exactly the log as it was at size *n*.

**The payment path is unchanged.** A separate process, `core-ledger-log` ([`packs/ledger_log`](../../ruby/core/packs/ledger_log)),
receives new journals from a database changefeed. A payment writes nothing more than before, and there is no new index on the
ledger. The process runs at the lowest priority, so under load sealing is delayed, not payments. When it is down, payments
continue and sealing catches up later. Once a day it also scans all journals, in case the changefeed missed one.

**Three independent implementations** compute the hashes: Ruby seals, Python checks the whole log every night, TypeScript checks
receipts in the browser. [One file of test vectors](../../test/ledger_log/vectors.json) keeps their formats identical. A fourth,
[`check-receipt.py`](../../web/public/check-receipt.py), is a single file without dependencies for people who do not want to rely
on our website.

**Receipts use selective disclosure.** Each line of a journal has its own salted hash, so a receipt shows some lines as text and
the others only as hashes. The payer sees the amount that left their wallet or card, the shop sees the amount it received and our
fee, and neither sees the other's account. The log contains only ids, no names or emails, so deleting a person's data does not
affect it.

**The device stores the last checkpoint.** After each check it keeps the newest checkpoint, and next time it requests a proof that
the log still begins with it. A checkpoint can also go to [Rekor](https://docs.sigstore.dev/logging/overview/), Sigstore's free
public log, every hour. That is off until `LEDGER_LOG_PUBLISH=rekor` is set, because published entries cannot be removed.

**A log reset is public.** After a restore to an earlier point in time, or with a new signing key, a log cannot continue. A new
one starts under a new name with a reason that is shown to everybody at `/books`. A device accepts a new log only if it has a
reason.

## Limits

- It detects changes, and does not prevent them. Detection requires an earlier checkpoint. `make tamper-drill` tries [ten of
  them](../scorecard.md#tamper-detection).
- It does not prove that an entry is correct. A false payment written by core itself is sealed like any other. The hourly balance
  check and the reconciliation with Stripe cover that case.
- Someone with access to both the database and the signing key can rewrite the history and sign it. The nightly check does not
  detect this. Every device that stored an earlier checkpoint does, and so does the public log if it is on. A device without an
  earlier checkpoint cannot.
- A payment is sealed [one to five seconds](../scorecard.md#tamper-detection) after it is made. Within that window it can still be
  changed undetected. Independent evidence exists only once somebody has verified a receipt or a checkpoint has been published.
- The browser check is code that we serve. `check-receipt.py` can be reviewed, saved and run independently.

## Not chosen

- **A hash in each journal of the one before it.** Every payment would wait for the previous one, and proving one entry would
  require the whole chain.
- **A blockchain.** There is only one writer, so no consensus is needed. The requirement is to detect changes made by that writer.
- **Sealing in the payment's transaction.** A single counter would serialise all payments, while sealing a second later has no
  drawback.
- **A database that keeps its own hashes, such as immudb or Amazon QLDB** (which was closed in 2025). It would either be a second
  store that has to be kept consistent with the ledger, or require migrating the whole ledger.

## Consequences

- It adds one process, one key (`LEDGER_LOG_KEY`, given only to that process) and about 170 bytes for each journal.
- Alerts: `LedgerHistoryChanged` pages the on-call person, `LedgerLogBehind` reports that sealing stopped
  ([runbook](../runbooks/ledger.md)).
- Every manual change to a journal is detected, even a well-meant one. Post a correcting journal instead.

## Formats

The formats of an existing log never change; a new format gets a new log name.

| | |
| --- | --- |
| Journal | `jwallet-journal-v1`, id, kind, reference type, reference id, the journal it reverses or `-`, time in microseconds; each followed by a line break |
| Posting | `jwallet-posting-v1`, id, account, owner type, owner id or `-`, purpose, amount in cents, currency; ordered by id |
| Salt of part *n* | HMAC-SHA256 with the entry's 32 random bytes over `part n` |
| Part | SHA-256 of its salt and its text |
| Leaf, node | SHA-256 of `0x00` and all parts, SHA-256 of `0x01`, left and right |
| Checkpoint | Name, size and root in base64, then a [signed note](https://c2sp.org/signed-note) with ECDSA P-256 over them |
| Receipt | `jwallet-receipt-v1`, a JSON file: the parts, place and path of each entry, the checkpoint and the public key |
