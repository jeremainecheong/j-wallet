-- Spreads the database over three regions, so that losing any one of them loses nothing and stops nothing
-- (docs/architecture/0035). Not a migration: a database whose servers are in one place keeps working as it is, and
-- would refuse this. Run it once as root, on a cluster whose servers were started with --locality=region=...:
--
--   cockroach sql < db/regions.sql
--
-- It can be run again. New tables follow the database by themselves. db/regions_check.sql says whether everything has arrived.

-- CockroachDB refuses while a table has settings of its own, and these have (0161, 0570). They come back below.
ALTER INDEX jwallet.integration.merchant_webhook_deliveries@merchant_webhook_deliveries_due CONFIGURE ZONE DISCARD;
ALTER TABLE jwallet.reports.positions CONFIGURE ZONE DISCARD;

-- Every table's leaders are in the primary region, next to the core that uses them. If it is lost, they go to the
-- secondary one, not to wherever a vote happens to fall.
ALTER DATABASE jwallet SET PRIMARY REGION "ap-southeast-1";
ALTER DATABASE jwallet ADD REGION IF NOT EXISTS "ap-southeast-5";
ALTER DATABASE jwallet ADD REGION IF NOT EXISTS "ap-southeast-3";
-- Five copies, two in the primary region, two in the secondary, one in the third. A commit needs three, so it always
-- has left the region it was made in before anybody is told.
ALTER DATABASE jwallet SURVIVE REGION FAILURE;
ALTER DATABASE jwallet SET SECONDARY REGION "ap-southeast-5";

ALTER INDEX jwallet.integration.merchant_webhook_deliveries@merchant_webhook_deliveries_due
  CONFIGURE ZONE USING gc.ttlseconds = 600;
ALTER TABLE jwallet.reports.positions CONFIGURE ZONE USING gc.ttlseconds = 600;

-- What CockroachDB keeps for itself (users, jobs, where every range is) has five copies already, spread as widely as
-- they can be. Its leaders belong next to everything else.
ALTER DATABASE system CONFIGURE ZONE USING
  lease_preferences = '[[+region=ap-southeast-1], [+region=ap-southeast-5]]';
ALTER RANGE meta CONFIGURE ZONE USING
  lease_preferences = '[[+region=ap-southeast-1], [+region=ap-southeast-5]]';
ALTER RANGE liveness CONFIGURE ZONE USING
  lease_preferences = '[[+region=ap-southeast-1], [+region=ap-southeast-5]]';
ALTER RANGE system CONFIGURE ZONE USING
  lease_preferences = '[[+region=ap-southeast-1], [+region=ap-southeast-5]]';
