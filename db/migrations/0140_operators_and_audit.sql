-- Staff who may use the ops console, their sessions, and an append-only
-- audit log of who did what. Merchants' own team activity is separate
-- (accounts schema); this log covers staff and security events.
USE jwallet;

CREATE SCHEMA IF NOT EXISTS ops;
CREATE SCHEMA IF NOT EXISTS audit;

CREATE TABLE IF NOT EXISTS ops.operators (
  id              UUID PRIMARY KEY,
  -- Lowercased and trimmed.
  email           STRING NOT NULL UNIQUE,
  name            STRING NOT NULL,
  -- VIEWER reads the console, OPERATOR may also act, ADMIN also reads the audit log.
  role            STRING NOT NULL CHECK (role IN ('VIEWER', 'OPERATOR', 'ADMIN')),
  status          STRING NOT NULL DEFAULT 'ACTIVE' CHECK (status IN ('ACTIVE', 'DISABLED')),
  -- scrypt, with its own random salt.
  password_salt   BYTES NOT NULL,
  password_hash   BYTES NOT NULL,
  -- Authenticator app secret, encrypted (Jwallet::Shared::FieldCipher).
  totp_secret     STRING NOT NULL,
  -- The newest authenticator time step used, so a code works once.
  totp_last_step  INT8 NOT NULL DEFAULT 0,
  failed_attempts INT8 NOT NULL DEFAULT 0,
  locked_until    TIMESTAMPTZ,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  last_sign_in_at TIMESTAMPTZ
);

CREATE TABLE IF NOT EXISTS ops.operator_sessions (
  -- SHA-256 of the session token; the token itself is never stored.
  token_hash   BYTES PRIMARY KEY,
  operator_id  UUID NOT NULL REFERENCES ops.operators (id),
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  last_seen_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  expires_at   TIMESTAMPTZ NOT NULL,
  revoked_at   TIMESTAMPTZ,
  INDEX operator_sessions_by_operator (operator_id)
);

CREATE TABLE IF NOT EXISTS audit.events (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  occurred_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  actor_type  STRING NOT NULL CHECK (actor_type IN ('operator', 'buyer', 'merchant', 'service', 'anonymous')),
  actor_id    STRING,
  -- Dotted, for example operator.signed_in.
  action      STRING NOT NULL,
  target      STRING,
  ip          STRING,
  details     JSONB NOT NULL DEFAULT '{}',
  INDEX audit_events_newest (occurred_at DESC, id),
  INDEX audit_events_by_actor (actor_type, actor_id, occurred_at DESC)
);

GRANT USAGE ON SCHEMA ops, audit TO ruby_core;
GRANT SELECT, INSERT, UPDATE ON ops.operators, ops.operator_sessions TO ruby_core;
-- Append-only: no service role can change or remove an event.
GRANT SELECT, INSERT ON audit.events TO ruby_core;

-- The console shows the log to ADMIN operators. It gets no access to the ops
-- schema, which holds credentials.
GRANT USAGE ON SCHEMA audit TO ops_reader;
GRANT SELECT ON audit.events TO ops_reader;
