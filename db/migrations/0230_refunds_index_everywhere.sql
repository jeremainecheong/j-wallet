-- 0280 and 0290 both create payments.refunds@refunds_by_order, and only 0280
-- keeps the amounts in it. A database that got 0290 first (they merged in
-- that order) kept the smaller index, so its lists of orders read the refunds
-- table once per refund. This gives every database the same index.
--
-- The old one is renamed and dropped last, so there is always one to read from.
USE jwallet;

-- safe: no query names this index
ALTER INDEX IF EXISTS payments.refunds@refunds_by_order RENAME TO refunds_by_order_before;
CREATE INDEX IF NOT EXISTS refunds_by_order ON payments.refunds (order_id, created_at) STORING (amount, status);
-- safe: no query names this index
DROP INDEX IF EXISTS payments.refunds@refunds_by_order_before;
