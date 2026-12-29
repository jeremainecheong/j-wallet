-- Passkeys: a buyer signs in, and opens the wallet on their phone again, with
-- their face, finger or screen lock. We keep the public half only; the private
-- half never leaves the buyer's device or password manager.
USE jwallet;

CREATE TABLE IF NOT EXISTS identity.passkeys (
  id            UUID PRIMARY KEY,
  buyer_id      UUID NOT NULL REFERENCES identity.buyer_accounts (buyer_id),
  -- The browser's id for the passkey, base64url.
  credential_id STRING NOT NULL UNIQUE,
  public_key    STRING NOT NULL,
  -- Goes up with each use on some devices, stays 0 on others. Going back means a copy is in use.
  sign_count    INT8 NOT NULL DEFAULT 0,
  -- Where it was made: "iPhone".
  name          STRING NOT NULL,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  last_used_at  TIMESTAMPTZ,
  INDEX passkeys_by_buyer (buyer_id, created_at)
);

-- What a device was asked to sign. Taken out the first time it is answered, right or wrong.
CREATE TABLE IF NOT EXISTS identity.passkey_challenges (
  id         UUID PRIMARY KEY,
  purpose    STRING NOT NULL CHECK (purpose IN ('ADD', 'USE')),
  -- Who it is for. Null when someone signs in without saying who they are.
  buyer_id   UUID,
  challenge  STRING NOT NULL,
  expires_at TIMESTAMPTZ NOT NULL
) WITH (ttl_expiration_expression = 'expires_at', ttl_job_cron = '@hourly');

GRANT SELECT, INSERT, UPDATE, DELETE ON identity.passkeys, identity.passkey_challenges TO ruby_core;
REVOKE ALL ON identity.passkeys, identity.passkey_challenges FROM ops_reader;
