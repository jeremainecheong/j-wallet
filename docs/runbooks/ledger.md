# Ledger

These three page at once, at any hour. They mean the record of who owns what is wrong.

## LedgerOutOfBalance

**Means.** Every journal must sum to zero, so all balances must too. They do not: money has appeared or vanished in our books.

**Confirm.**

```sql
SELECT currency, sum(amount) FROM monitoring.balances GROUP BY currency;
-- journals that do not sum to zero
SELECT journal_id, sum(amount) FROM ledger.postings GROUP BY journal_id HAVING sum(amount) != 0;
```

**Do.**
1. Stop new money movement: `kubectl -n jwallet scale deployment/core --replicas=0`. Buyers see "try again"; nothing is lost.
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
