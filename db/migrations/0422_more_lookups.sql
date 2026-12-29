-- Queries that read a whole table once it is large (make check-queries). Refunding an order read every payment
-- anyone ever made: the index there was knows only about the ones that succeeded.
USE jwallet;

CREATE INDEX IF NOT EXISTS payments_by_order ON payments.payments (order_id);

-- Which product photos are in use, asked at every upload.
CREATE INDEX IF NOT EXISTS till_items_with_photo ON orders.till_items (merchant_id, photo_id) WHERE photo_id IS NOT NULL;

-- Asked when a bank account is removed.
CREATE INDEX IF NOT EXISTS auto_topups_by_bank_account ON wallet.auto_topups (bank_account_id) WHERE bank_account_id IS NOT NULL;

-- What a subscription ever charged, with what failed, and every shift of one person: both only had an index for some of them.
CREATE INDEX IF NOT EXISTS charges_by_subscription ON subscriptions.charges (subscription_id, number DESC);
CREATE INDEX IF NOT EXISTS staff_shifts_by_person ON onboarding.staff_shifts (staff_id, started_at);
