-- Managers run the tills and staff of a place; they and cashiers can be kept to some of a shop's locations.
USE jwallet;

ALTER TABLE accounts.memberships DROP CONSTRAINT IF EXISTS check_role;
ALTER TABLE accounts.memberships ADD CONSTRAINT check_role
  CHECK (role IN ('OWNER', 'ADMIN', 'DEVELOPER', 'SUPPORT', 'VIEWER', 'MANAGER', 'CASHIER'));
ALTER TABLE accounts.invites DROP CONSTRAINT IF EXISTS check_role;
ALTER TABLE accounts.invites ADD CONSTRAINT check_role
  CHECK (role IN ('OWNER', 'ADMIN', 'DEVELOPER', 'SUPPORT', 'VIEWER', 'MANAGER', 'CASHIER'));

-- A list of location ids. NULL is everywhere; an empty list would be nowhere. A location that closes stays in the
-- list, so closing the only one somebody has never opens the others to them.
ALTER TABLE accounts.memberships ADD COLUMN IF NOT EXISTS location_ids JSONB;
ALTER TABLE accounts.invites ADD COLUMN IF NOT EXISTS location_ids JSONB;
