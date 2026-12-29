-- Notifications on phones and computers (web push). The same shape as email:
-- a row is queued once per event and device, and the mailer's sender delivers
-- it afterwards.
USE jwallet;

-- A browser that said yes. One browser can hold a wallet and a shop's
-- dashboard, so it counts once for each, and belongs to whoever is signed in.
CREATE TABLE IF NOT EXISTS integration.push_subscriptions (
  id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  audience      STRING NOT NULL CHECK (audience IN ('buyer', 'user')),
  -- "buyer:<id>", or "user:<id>" for someone on a shop's team.
  owner         STRING NOT NULL,
  -- The dashboard session that turned it on; signing that out ends it.
  session_id    UUID,
  -- Whoever holds the address and keys can write to the device, so they are
  -- encrypted, and found by hash.
  endpoint_hash BYTES NOT NULL,
  sealed        BYTES NOT NULL,
  -- Off: the notification says that money came in, never how much or from whom.
  show_details  BOOL NOT NULL DEFAULT false,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  -- When the app was last opened there. A device nobody opens for 60 days is let go.
  last_seen_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE INDEX push_subscriptions_by_endpoint (endpoint_hash, audience),
  INDEX push_subscriptions_by_owner (owner, last_seen_at DESC),
  INDEX push_subscriptions_by_session (session_id) WHERE session_id IS NOT NULL
) WITH (ttl_expiration_expression = $$(last_seen_at AT TIME ZONE 'UTC' + INTERVAL '60 days') AT TIME ZONE 'UTC'$$, ttl_job_cron = '@daily');

-- Only choices people made. No row means the kind is on.
CREATE TABLE IF NOT EXISTS integration.push_preferences (
  owner      STRING NOT NULL,
  category   STRING NOT NULL,
  enabled    BOOL NOT NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (owner, category)
);

CREATE TABLE IF NOT EXISTS integration.push_messages (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  subscription_id UUID NOT NULL REFERENCES integration.push_subscriptions (id) ON DELETE CASCADE,
  -- One notification per event and device: "sale/<order id>".
  dedupe_key      STRING NOT NULL,
  category        STRING NOT NULL,
  -- {"title", "body", "path", "tag"}, already worded for this device.
  content         JSONB NOT NULL,
  status          STRING NOT NULL DEFAULT 'PENDING' CHECK (status IN ('PENDING', 'SENT', 'FAILED', 'EXPIRED')),
  attempts        INT4 NOT NULL DEFAULT 0,
  next_attempt_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  -- Old news is not worth a buzz.
  expires_at      TIMESTAMPTZ NOT NULL,
  last_error      STRING,
  sent_at         TIMESTAMPTZ,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE INDEX push_messages_once (subscription_id, dedupe_key),
  INDEX push_messages_due (next_attempt_at) WHERE status = 'PENDING'
) WITH (ttl_expiration_expression = $$(created_at AT TIME ZONE 'UTC' + INTERVAL '7 days') AT TIME ZONE 'UTC'$$, ttl_job_cron = '@daily');

GRANT SELECT, INSERT, UPDATE, DELETE ON integration.push_subscriptions, integration.push_preferences, integration.push_messages TO ruby_core;
GRANT SELECT, UPDATE, DELETE ON integration.push_subscriptions TO mailer;
GRANT SELECT ON integration.push_preferences TO mailer;
GRANT SELECT, INSERT, UPDATE, DELETE ON integration.push_messages TO mailer;
