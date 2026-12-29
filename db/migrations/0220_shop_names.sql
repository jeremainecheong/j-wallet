-- Support staff read a shop by its name, not its number. The console's
-- read-only role sees this and nothing else about a merchant.
USE jwallet;

GRANT USAGE ON SCHEMA onboarding TO ops_reader;
CREATE VIEW IF NOT EXISTS onboarding.shop_names AS SELECT id, name FROM onboarding.merchants;
GRANT SELECT ON onboarding.shop_names TO ops_reader;
