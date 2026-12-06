# Runbooks

Added as each failure mode becomes real:

- A payment attempt stuck in `UNKNOWN`
- A reconciliation exception against Stripe: [stripe-reconciliation-exception.md](stripe-reconciliation-exception.md) (drift from the ledger integrity check is separate)
- A failed payout
- A Python service reporting the GIL on
