-- Every payment wrote 32 rows and index entries, and that is what limits how many payments
-- the database can take. This file adds indexes that do the work of two old ones each, or
-- leave out the payments they are of no use to. 0532 drops the old ones, once no running
-- version names them (docs/architecture/0024).
USE jwallet;

-- A payment is written when it has succeeded (check_status), so "one success for each way of
-- paying" needs no condition. Without it this index also finds the payments of an order for a
-- query that does not mention the status, which payments_by_order was there for.
CREATE UNIQUE INDEX IF NOT EXISTS payments_one_per_order_method ON payments.payments (order_id, method);

-- Only card payments come from an attempt.
CREATE UNIQUE INDEX IF NOT EXISTS payments_one_per_attempt ON payments.payments (payment_attempt_id)
  WHERE payment_attempt_id IS NOT NULL;

-- Checks are looked up by what they became to note that a card was declined or a sale
-- disputed. Neither happens to a payment from a wallet.
CREATE INDEX IF NOT EXISTS assessments_to_decline ON risk.assessments (reference_id)
  WHERE reference_id IS NOT NULL AND operation <> 'wallet_payment';
CREATE INDEX IF NOT EXISTS assessments_to_dispute ON risk.assessments (order_id)
  WHERE order_id IS NOT NULL AND operation <> 'wallet_payment';

-- The operations console finds a journal by what it is about. For a payment from a wallet it
-- asks the payment, which names its journal, so those journals need no entry here. Nearly all
-- are that kind. journals_by_reference also could not find an id without knowing its type.
CREATE INDEX IF NOT EXISTS journals_about ON ledger.journals (reference_id, reference_type) WHERE kind <> 'wallet_payment';
CREATE INDEX IF NOT EXISTS journals_reversing ON ledger.journals (reverses_journal_id) WHERE reverses_journal_id IS NOT NULL;
