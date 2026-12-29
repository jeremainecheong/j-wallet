-- Email. A row in integration.emails is written in the same transaction as the
-- change it tells someone about (or by the mailer's event consumer, once per
-- event), and the mailer's sender delivers it afterwards. The queue is the
-- outbox: nothing calls a mail provider inside a transaction.
USE jwallet;

CREATE TABLE IF NOT EXISTS integration.emails (
  id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  -- One email per key, however many times it is queued: "receipt/<order id>".
  dedupe_key          STRING NOT NULL UNIQUE,
  template            STRING NOT NULL,
  category            STRING NOT NULL,
  -- Lower is sent first: sign-in codes must not wait behind receipts.
  priority            INT4 NOT NULL DEFAULT 2,
  recipient           STRING NOT NULL,
  -- "buyer:<id>" or "merchant:<id>"; whose preferences apply. NULL for people
  -- without an account yet (sign-in codes, invites).
  owner               STRING,
  data                JSONB NOT NULL DEFAULT '{}',
  -- One-time codes and links, AES-256-GCM encrypted, erased once the email
  -- is no longer pending.
  secrets             BYTES,
  status              STRING NOT NULL DEFAULT 'PENDING' CHECK (status IN ('PENDING', 'SENT', 'FAILED', 'EXPIRED')),
  -- Attempts claimed so far, and the fencing token for recording an outcome.
  attempts            INT4 NOT NULL DEFAULT 0,
  next_attempt_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
  -- When an attempt was first started without a known outcome (a timeout, a
  -- crash). Such an email may already be sent, so it is only tried again
  -- while the provider still recognises its idempotency key.
  in_doubt_since      TIMESTAMPTZ,
  -- Not worth sending after this (a code that no longer works).
  expires_at          TIMESTAMPTZ,
  provider            STRING,
  provider_message_id STRING,
  last_error          STRING,
  sent_at             TIMESTAMPTZ,
  created_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT secrets_only_while_pending CHECK (secrets IS NULL OR status = 'PENDING'),
  INDEX emails_by_owner (owner, created_at DESC)
);

CREATE INDEX IF NOT EXISTS emails_due ON integration.emails (priority, next_attempt_at) WHERE status = 'PENDING';

-- Only choices people made. No row means the email is on.
CREATE TABLE IF NOT EXISTS integration.email_preferences (
  owner      STRING NOT NULL,
  category   STRING NOT NULL,
  enabled    BOOL NOT NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (owner, category)
);

-- Where MAIL_PROVIDER=inbox delivers: a pretend inbox the web app shows at
-- /inbox, so the demo needs no mail provider. Empty on real deployments.
CREATE TABLE IF NOT EXISTS integration.demo_inbox (
  id        UUID PRIMARY KEY,
  recipient STRING NOT NULL,
  sender    STRING NOT NULL,
  subject   STRING NOT NULL,
  preview   STRING NOT NULL,
  html      STRING NOT NULL,
  text      STRING NOT NULL,
  sent_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  INDEX demo_inbox_newest (sent_at DESC),
  INDEX demo_inbox_by_recipient (recipient, sent_at DESC)
);

-- The mailer reads what an email needs to say and writes only the queue.
CREATE USER IF NOT EXISTS mailer;
GRANT CONNECT ON DATABASE jwallet TO mailer;
GRANT USAGE ON SCHEMA integration, identity, onboarding, accounts, wallet, orders, payments, funds, cases TO mailer;
GRANT SELECT ON accounts.users, accounts.memberships, identity.buyer_accounts, identity.saved_payment_methods, onboarding.merchants, onboarding.people,
  onboarding.legal_entities, wallet.wallets, wallet.transfers, wallet.topups, orders.orders, orders.funding_plans,
  payments.payments, payments.payment_attempts, payments.refunds, funds.payouts, cases.disputes TO mailer;
GRANT SELECT, INSERT, UPDATE ON integration.emails, integration.demo_inbox TO mailer;
GRANT SELECT ON integration.email_preferences TO mailer;
