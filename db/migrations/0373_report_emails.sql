-- Who gets their shop's figures by email, and when the next one goes out.
USE jwallet;

CREATE TABLE IF NOT EXISTS reports.emails (
  merchant_id UUID NOT NULL REFERENCES onboarding.merchants (id),
  -- Checked again before each email: someone who left the team gets no more.
  user_id     UUID NOT NULL,
  every       STRING NOT NULL CHECK (every IN ('DAY', 'WEEK', 'MONTH')),
  -- Seven in the morning at the shop, once the day, week or month is over.
  next_at     TIMESTAMPTZ NOT NULL,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (merchant_id, user_id, every),
  INDEX report_emails_due (next_at)
);

GRANT SELECT, INSERT, UPDATE, DELETE ON reports.emails TO ruby_core;
GRANT SELECT ON reports.emails TO ops_reader;
