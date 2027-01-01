# Ledger

The first five page at once, at any hour. They mean the record of who owns what is wrong.

## LedgerOutOfBalance

**Means.** Every journal must sum to zero, so all balances must too. They do not: money has appeared or vanished in our books.

**Confirm.**

```sql
SELECT currency, sum(amount) FROM monitoring.balances GROUP BY currency;
-- journals that do not sum to zero
SELECT journal_id, sum(amount) FROM ledger.postings GROUP BY journal_id HAVING sum(amount) != 0;
```

**Do.**
1. Stop new money movement: `kubectl -n jwallet scale deployment/core --replicas=0` (`rollout/core` with gradual releases). Buyers see "try again"; nothing is lost.
2. If a journal is listed, find what wrote it from its trace or `ledger.journals`. If none is, a balance was
   written without its journal: go to [LedgerDrift](#ledgerdrift), which names the account.
3. Roll back the release that introduced it, post a correcting journal through core, trigger `ledger-integrity`,
   and scale core back up when it passes.

**Never** edit a balance or a posting to make the sum work.

## NegativeBalance

**Means.** An account that must not be overdrawn is. Someone spent money they did not have, or a hold was released twice.

**Confirm.** `SELECT a.id, a.owner_type, a.owner_id, a.purpose, b.amount FROM ledger.balances b JOIN ledger.ledger_accounts a ON a.id = b.ledger_account_id WHERE a.non_negative AND b.amount < 0;`

**Do.** Read the account's last journals (`ledger.postings` by `ledger_account_id`). Stop the buyer from sending
money, or the shop from being paid out, with [`bin/restrict`](README.md#stop-a-buyer-or-a-shop), then correct it with a journal. Merchant *pending* balances may go negative by design and are not counted here.

## LedgerDrift

**Means.** The hourly integrity check added up an account's postings and got a different number than its balance.

**Confirm.** Ops console, Reconciliation, kind `drift`: it shows the account, the stored balance and the recomputed one.
Trigger `ledger-integrity` once more; a real drift stays.

**Do.** The postings are the truth. Find the first run that saw it and what was deployed just before. Correct through
core, never by updating `ledger.balances`. Close the exception with a note once a run finds nothing.

## UnexplainedMoney

**Means.** Money sits in an account that only holds it between two events, and no open payout, refund, hold, dispute or bank
top-up says why. The books still add up; something was booked and then forgotten, or ended without its journal.

**Confirm.** `SELECT * FROM monitoring.clearing WHERE unexplained != 0;` names the account. For a shop's payouts:

```sql
SELECT a.owner_id, b.amount AS booked, COALESCE(sum(p.amount + p.fee), 0) AS open_payouts
  FROM ledger.ledger_accounts a JOIN ledger.balances b ON b.ledger_account_id = a.id
  LEFT JOIN funds.payouts p ON p.merchant_id = a.owner_id AND p.currency = a.currency
        AND p.status IN ('PENDING', 'TRANSFERRED', 'FAILED')
 WHERE a.purpose = 'payout_in_transit' GROUP BY 1, 2 HAVING b.amount != COALESCE(sum(p.amount + p.fee), 0);
```

**Do.** Find the account's last journals and what they refer to (`reference_type`, `reference_id`): one of them changed the
money without changing its row, or the other way round. Fix the code first, then correct through core with a journal.
[`0470_clearing.sql`](../../db/migrations/0470_clearing.sql) has the reason that each account needs.

## LedgerHistoryChanged

**Means.** Every journal is sealed into a log that can only grow ([how](../architecture/0023-the-books-are-sealed.md)).
The daily check worked everything out again from the ledger as it is now, and it no longer fits. Somebody or something
changed the past, which no code of ours ever does.

**Confirm.** Ops console, Reconciliation, source `ledger_log`. `check` says what is wrong:

| `check` | What changed |
| --- | --- |
| `journal_changed`, `journal_deleted` | That journal, one of its postings, or whom an account belongs to |
| `journal_not_sealed` | A journal appeared without the sealing process seeing it, more than ten minutes ago |
| `entries_missing`, `hash_changed`, `checkpoint_broken` | The log itself, so whoever did it tried to hide something |
| `signature_wrong` | A checkpoint was written by someone without the key |

**Do.**
1. If the database was just restored, that is why: [start a new log](restore-the-database.md#the-ledger-log). Otherwise treat it as an attack.
2. Do not repair anything yet. `SELECT * FROM ledger.journals AS OF SYSTEM TIME '-3h' WHERE id = '...'` shows the row
   as it was, for four hours after the change; after that a [backup](restore-the-database.md) does.
3. Find who had write access to the database, and replace its passwords and `LEDGER_LOG_KEY`.
4. Once the ledger is right again, run `ledger-log` again and close the exceptions when it finds nothing.

## LedgerLogBehind

**Means.** Payments work, but nothing has been sealed for ten minutes. Receipts say "not sealed yet".

**Confirm.** `kubectl -n jwallet logs deployment/core-ledger-log`, or `SELECT * FROM monitoring.ledger_log`.

**Do.** `KeyChanged` in the log: `LEDGER_LOG_KEY` is not the key the log was opened with; put the old one back, or
start a new log. Anything about `CHANGEFEED`: `SET CLUSTER SETTING kv.rangefeed.enabled = true`. After more than three hours
it catches up by reading all journals once, which takes about five minutes per million.
