-- Questions people send from the help centre, and the conversation that
-- follows (ruby/core/packs/help_desk). Whoever writes may have no account, so
-- the address they gave and the link we mail to it are all that ties a
-- conversation to a person.
USE jwallet;

CREATE SCHEMA IF NOT EXISTS help_desk;

CREATE TABLE IF NOT EXISTS help_desk.requests (
  id              UUID PRIMARY KEY,
  -- What a person reads out on the phone: H-7K4PQ2.
  reference       STRING NOT NULL UNIQUE,
  topic           STRING NOT NULL,
  -- OPEN waits for us, ANSWERED waits for them.
  state           STRING NOT NULL DEFAULT 'OPEN' CHECK (state IN ('OPEN', 'ANSWERED', 'CLOSED')),
  email           STRING NOT NULL,
  -- Encrypted: their name, and the secret in the link we mail them.
  name            STRING,
  secret          STRING NOT NULL,
  secret_digest   STRING NOT NULL UNIQUE,
  -- When the link was first opened, which shows that the address is theirs.
  confirmed_at    TIMESTAMPTZ,
  -- Since when it is in this state: for OPEN, how long they have waited.
  state_since     TIMESTAMPTZ NOT NULL DEFAULT now(),
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  INDEX requests_by_state (state, state_since),
  INDEX requests_by_email (email, created_at DESC)
);

CREATE TABLE IF NOT EXISTS help_desk.messages (
  id          UUID PRIMARY KEY,
  request_id  UUID NOT NULL REFERENCES help_desk.requests (id) ON DELETE CASCADE,
  author      STRING NOT NULL CHECK (author IN ('CUSTOMER', 'STAFF')),
  -- Between staff. Never shown or mailed to the customer.
  internal    BOOL NOT NULL DEFAULT false,
  -- Encrypted.
  body        STRING NOT NULL,
  operator_id UUID REFERENCES ops.operators (id),
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT staff_have_names CHECK ((author = 'STAFF') = (operator_id IS NOT NULL)),
  CONSTRAINT only_staff_write_notes CHECK (author = 'STAFF' OR NOT internal),
  INDEX messages_by_request (request_id, created_at)
);

GRANT USAGE ON SCHEMA help_desk TO ruby_core;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA help_desk TO ruby_core;
