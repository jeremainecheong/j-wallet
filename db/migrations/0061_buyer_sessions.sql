-- Sign out of every device: buyer session tokens issued before this time
-- are refused by edge_api. NULL means the buyer never signed out everywhere.
USE jwallet;

ALTER TABLE identity.buyer_accounts ADD COLUMN IF NOT EXISTS sessions_valid_after TIMESTAMPTZ;
