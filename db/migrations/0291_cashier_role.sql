-- Cashiers work the till and see nothing else of the business.
USE jwallet;

ALTER TABLE accounts.memberships DROP CONSTRAINT IF EXISTS check_role;
ALTER TABLE accounts.memberships ADD CONSTRAINT check_role
  CHECK (role IN ('OWNER', 'ADMIN', 'DEVELOPER', 'SUPPORT', 'VIEWER', 'CASHIER'));
ALTER TABLE accounts.invites DROP CONSTRAINT IF EXISTS check_role;
ALTER TABLE accounts.invites ADD CONSTRAINT check_role
  CHECK (role IN ('OWNER', 'ADMIN', 'DEVELOPER', 'SUPPORT', 'VIEWER', 'CASHIER'));
