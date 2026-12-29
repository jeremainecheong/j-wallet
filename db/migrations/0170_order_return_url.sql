-- Where checkout sends the buyer after paying, chosen by the merchant per
-- order. Empty when the merchant gave none.
USE jwallet;

ALTER TABLE orders.orders ADD COLUMN IF NOT EXISTS return_url STRING NOT NULL DEFAULT '';
