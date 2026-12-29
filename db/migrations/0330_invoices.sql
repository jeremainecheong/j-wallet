-- Invoices and quotes a shop sends its customers. Nothing here moves money:
-- each payment is an ordinary order that names its invoice, so refunds,
-- disputes, fees and payouts work as for any other sale. An invoice may be
-- paid by several orders, one at a time.
USE jwallet;

CREATE TABLE IF NOT EXISTS orders.invoices (
  id               UUID PRIMARY KEY,
  -- The public part of the address, /i/<code>. Longer than a payment link's,
  -- because the page shows who the customer is.
  code             STRING NOT NULL UNIQUE,
  merchant_id      UUID NOT NULL REFERENCES onboarding.merchants (id),
  kind             STRING NOT NULL CHECK (kind IN ('INVOICE', 'QUOTE')),
  -- Given when it is sent, in order and without gaps. NULL for a draft.
  number           STRING,
  customer_name    STRING NOT NULL,
  -- Empty when the shop hands over the address itself.
  customer_email   STRING NOT NULL DEFAULT '',
  customer_address STRING NOT NULL DEFAULT '',
  -- [{"name", "quantity", "price", "tax_rate_id", "amount", "tax"}] and
  -- [{"name", "percent_ppm", "amount"}]. Worked out again while a draft is
  -- edited, and fixed from the moment it is sent.
  lines            JSONB NOT NULL,
  taxes            JSONB NOT NULL DEFAULT '[]',
  currency         STRING(3) NOT NULL,
  subtotal         INT8 NOT NULL,
  tax              INT8 NOT NULL DEFAULT 0,
  -- Whether the prices on the lines already include it.
  tax_inclusive    BOOL NOT NULL DEFAULT false,
  total            INT8 NOT NULL CHECK (total > 0),
  -- Asked for first; NULL for none.
  deposit          INT8 CHECK (deposit > 0 AND deposit < total),
  -- Whether the customer may pay any part they like.
  part_payments    BOOL NOT NULL DEFAULT false,
  note             STRING NOT NULL DEFAULT '',
  issued_on        DATE,
  -- An invoice is overdue after this day; a quote can be accepted up to it.
  due_on           DATE NOT NULL,
  -- A quote only: days from accepting it to the invoice's due date.
  due_days         INT4,
  -- What came in: orders paid through jwallet, and what the shop recorded by
  -- hand. Kept here because lists and reminders ask for it all the time;
  -- written only in the transaction that completes the order or the record.
  paid             INT8 NOT NULL DEFAULT 0 CHECK (paid >= 0),
  paid_elsewhere   INT8 NOT NULL DEFAULT 0 CHECK (paid_elsewhere >= 0),
  paid_at          TIMESTAMPTZ,
  -- The one order that could be paid now.
  order_id         UUID UNIQUE REFERENCES orders.orders (id),
  remind           BOOL NOT NULL DEFAULT true,
  next_reminder_at TIMESTAMPTZ,
  reminded_at      TIMESTAMPTZ,
  reminders        INT4 NOT NULL DEFAULT 0,
  -- An invoice only: the quote it came from.
  quote_id         UUID UNIQUE REFERENCES orders.invoices (id),
  answer           STRING CHECK (answer IN ('ACCEPTED', 'DECLINED')),
  -- The name typed by whoever accepted it.
  answered_by      STRING NOT NULL DEFAULT '',
  answered_at      TIMESTAMPTZ,
  -- The team member (accounts.users) who made it. NULL when made with an API key.
  created_by       UUID,
  created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  sent_at          TIMESTAMPTZ,
  viewed_at        TIMESTAMPTZ,
  cancelled_at     TIMESTAMPTZ,
  UNIQUE (merchant_id, kind, number),
  -- Backstop for the check in core: nobody pays more than was asked.
  CONSTRAINT never_overpaid CHECK (paid + paid_elsewhere <= total),
  CONSTRAINT numbered_when_sent CHECK ((sent_at IS NULL) = (number IS NULL)),
  CONSTRAINT quotes_are_not_paid CHECK (kind = 'INVOICE' OR (paid = 0 AND paid_elsewhere = 0 AND order_id IS NULL)),
  CONSTRAINT only_quotes_are_answered CHECK (kind = 'QUOTE' OR answer IS NULL),
  INDEX invoices_by_merchant (merchant_id, kind, created_at DESC, id DESC),
  INDEX invoices_sent (merchant_id, sent_at)
);

-- What is still owed, for lists and totals.
CREATE INDEX IF NOT EXISTS invoices_unpaid ON orders.invoices (merchant_id, due_on)
  WHERE kind = 'INVOICE' AND sent_at IS NOT NULL AND paid_at IS NULL AND cancelled_at IS NULL;
CREATE INDEX IF NOT EXISTS invoices_to_remind ON orders.invoices (next_reminder_at) WHERE next_reminder_at IS NOT NULL;

-- The last number given out.
CREATE TABLE IF NOT EXISTS orders.invoice_numbers (
  merchant_id UUID NOT NULL REFERENCES onboarding.merchants (id),
  kind        STRING NOT NULL,
  last        INT8 NOT NULL,
  PRIMARY KEY (merchant_id, kind)
);

-- What new invoices start with, and what every one of them says about the shop.
CREATE TABLE IF NOT EXISTS orders.invoice_settings (
  merchant_id UUID PRIMARY KEY REFERENCES onboarding.merchants (id),
  address     STRING NOT NULL DEFAULT '',
  note        STRING NOT NULL DEFAULT '',
  due_days    INT4 NOT NULL DEFAULT 14 CHECK (due_days BETWEEN 0 AND 365),
  remind      BOOL NOT NULL DEFAULT true
);

-- Money the shop got some other way: cash, a bank transfer, a cheque. The
-- shop's own word for it. It never touched jwallet, so no ledger entry exists.
CREATE TABLE IF NOT EXISTS orders.invoice_payments_elsewhere (
  id          UUID PRIMARY KEY,
  invoice_id  UUID NOT NULL REFERENCES orders.invoices (id),
  amount      INT8 NOT NULL CHECK (amount > 0),
  method      STRING NOT NULL CHECK (method IN ('CASH', 'BANK_TRANSFER', 'CHEQUE', 'OTHER')),
  paid_on     DATE NOT NULL,
  recorded_by UUID,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  removed_at  TIMESTAMPTZ,
  INDEX payments_elsewhere_by_invoice (invoice_id, created_at)
);

ALTER TABLE orders.orders ADD COLUMN IF NOT EXISTS invoice_id UUID REFERENCES orders.invoices (id);
CREATE INDEX IF NOT EXISTS orders_by_invoice ON orders.orders (invoice_id, created_at DESC)
  STORING (status, amount, completed_at) WHERE invoice_id IS NOT NULL;
-- What invoices brought a shop lately.
CREATE INDEX IF NOT EXISTS invoice_payments_by_merchant ON orders.orders (merchant_id, completed_at)
  STORING (amount) WHERE invoice_id IS NOT NULL AND status = 'COMPLETED';

-- Names and addresses of people who may have no account: not for the ops console.
REVOKE SELECT ON orders.invoices FROM ops_reader;
