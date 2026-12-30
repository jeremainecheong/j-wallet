-- Does every bit of money that is on its way have a reason?
--
-- Some ledger accounts only hold money between two events: a payout on its
-- way to the bank, a card refund Stripe has not confirmed, a hold, a dispute.
-- Each has to equal the payouts, refunds, holds and disputes that are open
-- right now. Adding up to zero (LedgerOutOfBalance) cannot see money that was
-- booked to the right account and then forgotten there; this can.
--
-- The idea is Stripe's: "Ledger: Stripe's system for tracking and validating
-- money movement" (https://stripe.dev/blog/ledger-stripe-system-for-tracking-and-validating-money-movement).
-- Theirs measures how much of what flowed in also cleared. Here the open rows
-- are in the same database and change in the same transactions, so the two
-- sides have to agree to the cent at every moment.
USE jwallet;

CREATE VIEW IF NOT EXISTS monitoring.clearing AS
  WITH reasons AS (
    SELECT merchant_id AS owner_id, 'payout_in_transit' AS purpose, currency, (amount + fee)::INT8 AS amount
      FROM funds.payouts WHERE status IN ('PENDING', 'TRANSFERRED', 'FAILED')
    UNION ALL
    SELECT NULL, 'connect_balances', currency, -amount
      FROM funds.payouts WHERE status IN ('TRANSFERRED', 'FAILED') AND stripe_transfer_id IS NOT NULL
    UNION ALL
    SELECT merchant_id, CASE kind WHEN 'RESERVE' THEN 'reserve' ELSE 'held' END, currency, amount
      FROM funds.holds WHERE status = 'ACTIVE'
    UNION ALL
    SELECT NULL, 'refund_in_transit', currency, amount FROM payments.refunds WHERE status = 'PENDING'
    UNION ALL
    SELECT NULL, 'bank_in_transit', currency, -advanced FROM wallet.topups WHERE status = 'PENDING'
    UNION ALL
    SELECT NULL, 'disputes_outstanding', currency, CASE kind WHEN 'WITHDRAWAL' THEN -amount ELSE amount END
      FROM cases.dispute_movements WHERE kind IN ('WITHDRAWAL', 'REINSTATEMENT', 'LOSS')
  ), explained AS (
    SELECT COALESCE(owner_id::STRING, '') AS owner, purpose, currency, sum(amount)::INT8 AS amount FROM reasons GROUP BY 1, 2, 3
  ), booked AS (
    SELECT COALESCE(a.owner_id::STRING, '') AS owner, a.purpose, a.currency, sum(b.amount)::INT8 AS amount
      FROM ledger.ledger_accounts AS a
      JOIN (SELECT ledger_account_id, amount FROM ledger.balances
            UNION ALL SELECT ledger_account_id, amount FROM ledger.balance_shards) AS b ON b.ledger_account_id = a.id
     WHERE a.owner_type IN ('platform', 'merchant')
       AND a.purpose IN ('payout_in_transit', 'connect_balances', 'reserve', 'held', 'refund_in_transit', 'bank_in_transit',
                         'disputes_outstanding')
     GROUP BY 1, 2, 3
  )
  SELECT COALESCE(b.purpose, e.purpose) AS purpose, COALESCE(b.currency, e.currency) AS currency,
         sum(abs(COALESCE(b.amount, 0)))::INT8 AS amount,
         sum(abs(COALESCE(b.amount, 0) - COALESCE(e.amount, 0)))::INT8 AS unexplained
    FROM booked AS b
    FULL JOIN explained AS e ON e.owner = b.owner AND e.purpose = b.purpose AND e.currency = b.currency
   GROUP BY 1, 2;
GRANT SELECT ON monitoring.clearing TO monitor;
