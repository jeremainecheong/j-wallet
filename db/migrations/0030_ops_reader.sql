-- Read-only role for the ops console (ruby/gems/jwallet-ops, mounted in
-- edge_api). It may SELECT from the money and case schemas and can write
-- nothing: any ops action goes through the service that owns the data.
-- Numbered high on purpose so it does not collide with the migrations other
-- PRs add; the default privileges below cover tables created after it.
USE jwallet;

CREATE USER IF NOT EXISTS ops_reader;
GRANT CONNECT ON DATABASE jwallet TO ops_reader;

GRANT USAGE ON SCHEMA wallet, orders, payments, ledger, funds, cases, recon TO ops_reader;
GRANT SELECT ON ALL TABLES IN SCHEMA wallet, orders, payments, ledger, funds, cases, recon TO ops_reader;

-- Tables created later by the migration runner (root) are readable too.
ALTER DEFAULT PRIVILEGES IN SCHEMA wallet, orders, payments, ledger, funds, cases, recon
  GRANT SELECT ON TABLES TO ops_reader;
