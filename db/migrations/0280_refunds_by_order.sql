-- What has gone back on each order of a page, and an order's own refunds.
-- Until now both read the whole refunds table. The index carries the columns
-- the sum needs, so a page of orders costs one short scan per order.
USE jwallet;

CREATE INDEX IF NOT EXISTS refunds_by_order ON payments.refunds (order_id, created_at) STORING (amount, status);
