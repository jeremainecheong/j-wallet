-- Someone without an account may pay an order by card, and leave an address
-- for the receipt. Only the mailer uses it.
USE jwallet;

ALTER TABLE payments.payment_attempts ADD COLUMN IF NOT EXISTS receipt_email STRING;
