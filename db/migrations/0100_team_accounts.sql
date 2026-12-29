-- Team accounts: people who sign in to the dashboard, the organisations they
-- belong to, and what each may do there.
--
-- An organisation is the tenant. It owns two merchants, one TEST and one
-- LIVE. Every order, payment, payout, webhook and balance already belongs to
-- a merchant, so test and live data are separate without a flag on each table.
USE jwallet;

CREATE SCHEMA IF NOT EXISTS accounts;
GRANT ALL ON SCHEMA accounts TO ruby_core;
ALTER DEFAULT PRIVILEGES IN SCHEMA accounts GRANT ALL ON TABLES TO ruby_core;

CREATE TABLE IF NOT EXISTS accounts.users (
  id              UUID PRIMARY KEY,
  -- Lowercased and trimmed. One user per address.
  email           STRING NOT NULL UNIQUE,
  name            STRING NOT NULL DEFAULT '',
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  last_sign_in_at TIMESTAMPTZ
);

-- One-time sign-in codes, stored hashed. Separate from the buyers' codes, so
-- a code sent for a wallet never opens a dashboard.
CREATE TABLE IF NOT EXISTS accounts.sign_in_codes (
  id          UUID PRIMARY KEY,
  email       STRING NOT NULL,
  code_hash   BYTES NOT NULL,
  expires_at  TIMESTAMPTZ NOT NULL,
  attempts    INT8 NOT NULL DEFAULT 0,
  consumed_at TIMESTAMPTZ,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  INDEX sign_in_codes_by_email (email, created_at DESC)
);

-- Dashboard sessions. Only a SHA-256 of each token is stored, so a copy of
-- this table signs nobody in.
CREATE TABLE IF NOT EXISTS accounts.sessions (
  id           UUID PRIMARY KEY,
  user_id      UUID NOT NULL REFERENCES accounts.users (id),
  token_hash   BYTES NOT NULL UNIQUE,
  user_agent   STRING NOT NULL DEFAULT '',
  ip           STRING NOT NULL DEFAULT '',
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  last_seen_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  expires_at   TIMESTAMPTZ NOT NULL,
  revoked_at   TIMESTAMPTZ,
  INDEX sessions_by_user (user_id, created_at DESC)
);

CREATE TABLE IF NOT EXISTS accounts.organisations (
  id         UUID PRIMARY KEY,
  name       STRING NOT NULL,
  created_by UUID NOT NULL REFERENCES accounts.users (id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Removing a member deletes the row; accounts.audit_events keeps the history.
CREATE TABLE IF NOT EXISTS accounts.memberships (
  organisation_id UUID NOT NULL REFERENCES accounts.organisations (id),
  user_id         UUID NOT NULL REFERENCES accounts.users (id),
  role            STRING NOT NULL CHECK (role IN ('OWNER', 'ADMIN', 'DEVELOPER', 'SUPPORT', 'VIEWER')),
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (organisation_id, user_id),
  INDEX memberships_by_user (user_id)
);

CREATE TABLE IF NOT EXISTS accounts.invites (
  id              UUID PRIMARY KEY,
  organisation_id UUID NOT NULL REFERENCES accounts.organisations (id),
  email           STRING NOT NULL,
  role            STRING NOT NULL CHECK (role IN ('OWNER', 'ADMIN', 'DEVELOPER', 'SUPPORT', 'VIEWER')),
  token_hash      BYTES NOT NULL UNIQUE,
  invited_by      UUID NOT NULL REFERENCES accounts.users (id),
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  sent_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
  expires_at      TIMESTAMPTZ NOT NULL,
  accepted_at     TIMESTAMPTZ,
  revoked_at      TIMESTAMPTZ,
  INDEX invites_by_organisation (organisation_id, created_at DESC),
  INDEX invites_by_email (email) WHERE accepted_at IS NULL AND revoked_at IS NULL
);

-- At most one open invite per address and organisation.
CREATE UNIQUE INDEX IF NOT EXISTS invites_one_open
  ON accounts.invites (organisation_id, email) WHERE accepted_at IS NULL AND revoked_at IS NULL;

-- Who did what in an organisation. Rows are only ever inserted.
CREATE TABLE IF NOT EXISTS accounts.audit_events (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  organisation_id UUID NOT NULL REFERENCES accounts.organisations (id),
  actor_user_id   UUID NOT NULL REFERENCES accounts.users (id),
  action          STRING NOT NULL,
  target          STRING NOT NULL DEFAULT '',
  detail          JSONB NOT NULL DEFAULT '{}',
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  INDEX audit_events_by_organisation (organisation_id, created_at DESC, id DESC)
);
REVOKE UPDATE, DELETE ON accounts.audit_events FROM ruby_core;
