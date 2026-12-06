-- Schemas: one per core module, plus integration, recon and reporting.
CREATE DATABASE IF NOT EXISTS jwallet;
USE jwallet;

CREATE SCHEMA IF NOT EXISTS identity;
CREATE SCHEMA IF NOT EXISTS onboarding;
CREATE SCHEMA IF NOT EXISTS wallet;
CREATE SCHEMA IF NOT EXISTS orders;
CREATE SCHEMA IF NOT EXISTS payments;
CREATE SCHEMA IF NOT EXISTS ledger;
CREATE SCHEMA IF NOT EXISTS funds;
CREATE SCHEMA IF NOT EXISTS cases;
CREATE SCHEMA IF NOT EXISTS integration;
CREATE SCHEMA IF NOT EXISTS recon;
CREATE SCHEMA IF NOT EXISTS reporting;

-- Roles. Ruby services own money; Python services read the ledger and write
-- only recon and reporting (ADR 0003). Local development uses insecure mode,
-- so these roles have no passwords; production would use certificates.
CREATE USER IF NOT EXISTS ruby_core;
CREATE USER IF NOT EXISTS python_recon;

GRANT CONNECT ON DATABASE jwallet TO ruby_core, python_recon;

GRANT ALL ON SCHEMA identity, onboarding, wallet, orders, payments, ledger, funds, cases, integration, recon TO ruby_core;
GRANT USAGE ON SCHEMA reporting TO ruby_core;

GRANT USAGE ON SCHEMA ledger, recon, reporting TO python_recon;
GRANT CREATE ON SCHEMA recon, reporting TO python_recon;

-- Tables created later by the migration runner (root) inherit these grants.
ALTER DEFAULT PRIVILEGES IN SCHEMA identity, onboarding, wallet, orders, payments, funds, cases, integration, recon
  GRANT ALL ON TABLES TO ruby_core;
-- The ledger is append-only even for core: no DELETE anywhere, and UPDATE is
-- revoked again on journals and postings in 0002.
ALTER DEFAULT PRIVILEGES IN SCHEMA ledger GRANT SELECT, INSERT, UPDATE ON TABLES TO ruby_core;
ALTER DEFAULT PRIVILEGES IN SCHEMA reporting GRANT SELECT ON TABLES TO ruby_core;
ALTER DEFAULT PRIVILEGES IN SCHEMA ledger GRANT SELECT ON TABLES TO python_recon;
ALTER DEFAULT PRIVILEGES IN SCHEMA recon, reporting GRANT SELECT, INSERT, UPDATE ON TABLES TO python_recon;
