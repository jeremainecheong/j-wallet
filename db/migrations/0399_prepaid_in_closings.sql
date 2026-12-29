-- What gift cards and deals paid at a till, beside balances and cards. Numbered after the table (0393) it changes.
USE jwallet;

ALTER TABLE orders.till_closings ADD COLUMN IF NOT EXISTS from_prepaid INT8 NOT NULL DEFAULT 0;
