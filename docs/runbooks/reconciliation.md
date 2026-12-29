# Reconciliation

## ReconciliationException

**Means.** Our record of a charge, refund, transfer or payout differs from Stripe's, and has for half an hour.
One of the two is wrong about real money.

**Do.** Follow [a Stripe reconciliation exception](stripe-reconciliation-exception.md): it explains the row, the usual
cause of each kind and how to close it. Large amounts first.

## ReconciliationNotRunning

**Means.** No run of this type has finished for three hours. Nothing is known to be wrong, but nobody is looking.

**Confirm.** `SELECT run_type, status, created_at, claimed_at, finished_at FROM recon.runs ORDER BY created_at DESC LIMIT 10;`

| You see | Cause | Do |
| --- | --- | --- |
| No new rows | Temporal is not starting runs | Check the orchestrator is up and the schedules exist: `kubectl -n jwallet exec deployment/orchestrator -- bin/schedules` |
| `QUEUED` rows piling up | The recon worker is down | Its logs; restart `deployment/recon` |
| `CLAIMED` for a long time | A slow run or a dead worker | Leases last five minutes, so another worker takes over. If it repeats, read the worker's logs |
| `FAILED` | The run raised | The error is in the recon logs. For `stripe_match`, check the Stripe key first |
