-- Customers: who comes back to a shop, what they agreed to, and what the shop
-- wrote to them.
--
-- customers.visits and customers.customers are worked out from orders and
-- payments and can be rebuilt from them at any time (Customers::Sync). Paying
-- never waits for them. Consents, notes and messages exist only here.
USE jwallet;

CREATE SCHEMA IF NOT EXISTS customers;
GRANT ALL ON SCHEMA customers TO ruby_core;
ALTER DEFAULT PRIVILEGES IN SCHEMA customers GRANT ALL ON TABLES TO ruby_core;

-- One row per shop that has looked at its customers.
CREATE TABLE IF NOT EXISTS customers.shops (
  merchant_id  UUID PRIMARY KEY REFERENCES onboarding.merchants (id),
  -- Without a visit for this long, a customer has lapsed.
  lapsed_days  INT4 NOT NULL DEFAULT 45 CHECK (lapsed_days BETWEEN 7 AND 365),
  -- Every order paid, refund and lost dispute up to here is counted.
  synced_to    TIMESTAMPTZ,
  -- When it was last brought up to date.
  synced_at    TIMESTAMPTZ
);

-- One buyer at one shop.
CREATE TABLE IF NOT EXISTS customers.customers (
  id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  merchant_id    UUID NOT NULL REFERENCES onboarding.merchants (id),
  buyer_id       UUID NOT NULL,
  -- What the shop calls someone who has not shared who they are.
  code           STRING(6) NOT NULL DEFAULT upper(substr(md5(gen_random_uuid()::STRING), 1, 6)),
  -- Visits that were not refunded in full. 0 hides the customer.
  visits         INT8 NOT NULL,
  -- What the shop kept, in the currency of the latest visit.
  spent          INT8 NOT NULL,
  currency       STRING(3) NOT NULL,
  first_visit_at TIMESTAMPTZ NOT NULL,
  last_visit_at  TIMESTAMPTZ NOT NULL,
  UNIQUE INDEX customers_by_shop (merchant_id, buyer_id) STORING (code, visits, spent, currency, first_visit_at, last_visit_at),
  INDEX customers_by_buyer (buyer_id)
);

-- One paid order. No foreign keys, so keeping this never locks a row a payment needs.
CREATE TABLE IF NOT EXISTS customers.visits (
  order_id    UUID PRIMARY KEY,
  merchant_id UUID NOT NULL,
  buyer_id    UUID NOT NULL,
  at          TIMESTAMPTZ NOT NULL,
  currency    STRING(3) NOT NULL,
  -- Money, without the part a reward covered.
  paid        INT8 NOT NULL,
  -- Refunded, or lost in a dispute.
  returned    INT8 NOT NULL,
  -- False once all of it went back.
  kept        BOOL NOT NULL,
  -- The shop's last message to this customer in the 14 days before.
  message_id  UUID,
  INDEX visits_by_customer (merchant_id, buyer_id, at DESC) STORING (currency, paid, returned, kept, message_id),
  INDEX visits_by_time (merchant_id, at) STORING (buyer_id, currency, paid, returned, kept),
  INDEX visits_after_message (message_id) STORING (buyer_id, currency, paid, returned, kept) WHERE message_id IS NOT NULL,
  INDEX visits_by_buyer (buyer_id)
);

-- What a buyer agreed to with one shop. A row with shared = false means they
-- were asked and said no, or took it back: they are not asked again.
CREATE TABLE IF NOT EXISTS customers.consents (
  merchant_id     UUID NOT NULL REFERENCES onboarding.merchants (id),
  buyer_id        UUID NOT NULL,
  -- The shop sees their first name and email.
  shared          BOOL NOT NULL,
  -- The shop may write to them.
  messages        BOOL NOT NULL,
  -- In the "stop these messages" link of every email. Can only change messages.
  stop_code       STRING NOT NULL UNIQUE DEFAULT encode(gen_random_bytes(18), 'hex'),
  last_message_at TIMESTAMPTZ,
  updated_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (merchant_id, buyer_id),
  INDEX consents_by_buyer (buyer_id),
  CONSTRAINT messages_need_an_address CHECK (shared OR NOT messages)
);

-- Every answer ever given: the proof that somebody agreed, and to which words.
CREATE TABLE IF NOT EXISTS customers.consent_log (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  merchant_id UUID NOT NULL,
  buyer_id    UUID NOT NULL,
  shared      BOOL NOT NULL,
  messages    BOOL NOT NULL,
  -- PAID (asked after a purchase), WALLET, or EMAIL (the link in a message).
  source      STRING NOT NULL CHECK (source IN ('PAID', 'WALLET', 'EMAIL')),
  -- Which version of the question they saw (Customers::Consents::WORDING).
  wording     INT4 NOT NULL,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  INDEX consent_log_by_buyer (buyer_id, created_at DESC)
);

-- What staff wrote down about a customer. Removing one deletes it.
CREATE TABLE IF NOT EXISTS customers.notes (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  customer_id UUID NOT NULL REFERENCES customers.customers (id) ON DELETE CASCADE,
  body        STRING NOT NULL,
  -- The team member (accounts.users).
  written_by  UUID NOT NULL,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  INDEX notes_by_customer (customer_id, created_at DESC)
);

-- A message a shop wrote, sent once to a group or a person, or by itself
-- whenever a customer lapses or reaches a number of visits.
CREATE TABLE IF NOT EXISTS customers.campaigns (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  merchant_id     UUID NOT NULL REFERENCES onboarding.merchants (id),
  kind            STRING NOT NULL CHECK (kind IN ('ONCE', 'AUTOMATIC')),
  audience        STRING NOT NULL CHECK (audience IN ('ALL', 'NEW', 'OCCASIONAL', 'REGULAR', 'LAPSED', 'ONE', 'VISITS')),
  -- ONE: who. VISITS: after how many.
  customer_id     UUID REFERENCES customers.customers (id) ON DELETE CASCADE,
  after_visits    INT4 CHECK (after_visits BETWEEN 2 AND 100),
  title           STRING NOT NULL,
  body            STRING NOT NULL,
  -- What the button opens. None without it.
  payment_link_id UUID REFERENCES orders.payment_links (id),
  -- ONCE goes from SENDING to DONE; AUTOMATIC from ON to DONE.
  status          STRING NOT NULL CHECK (status IN ('SENDING', 'ON', 'DONE')),
  created_by      STRING NOT NULL,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  done_at         TIMESTAMPTZ,
  CONSTRAINT one_names_a_customer CHECK ((audience = 'ONE') = (customer_id IS NOT NULL)),
  CONSTRAINT visits_says_how_many CHECK ((audience = 'VISITS') = (after_visits IS NOT NULL)),
  CONSTRAINT automatic_has_a_moment CHECK (kind = 'ONCE' AND audience != 'VISITS' OR kind = 'AUTOMATIC' AND audience IN ('LAPSED', 'VISITS')),
  INDEX campaigns_by_shop (merchant_id, created_at DESC),
  INDEX campaigns_at_work (merchant_id) WHERE status != 'DONE',
  UNIQUE INDEX campaigns_one_automatic (merchant_id, audience) WHERE status = 'ON'
);

-- One message to one customer.
CREATE TABLE IF NOT EXISTS customers.messages (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  campaign_id UUID NOT NULL REFERENCES customers.campaigns (id) ON DELETE CASCADE,
  customer_id UUID NOT NULL REFERENCES customers.customers (id) ON DELETE CASCADE,
  merchant_id UUID NOT NULL,
  buyer_id    UUID NOT NULL,
  -- What it was for; one message each. A campaign's id, or "LAPSED/12" for
  -- the time they lapsed after 12 visits, so a rewritten text is not sent again.
  occasion    STRING NOT NULL,
  sent_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (customer_id, occasion),
  INDEX messages_by_campaign (campaign_id),
  INDEX messages_by_customer (merchant_id, buyer_id, sent_at DESC)
);

-- What changed at one shop since the last look.
CREATE INDEX IF NOT EXISTS orders_paid_by_merchant ON orders.orders (merchant_id, completed_at) WHERE completed_at IS NOT NULL;
ALTER TABLE payments.refunds ADD COLUMN IF NOT EXISTS merchant_id UUID;
UPDATE payments.refunds AS r SET merchant_id = o.merchant_id
  FROM orders.orders AS o WHERE o.id = r.order_id AND r.merchant_id IS NULL;
CREATE INDEX IF NOT EXISTS refunds_changed_by_merchant ON payments.refunds (merchant_id, (COALESCE(completed_at, created_at)));
