-- A message some days after a first visit, and a customer's own reward in a message.
USE jwallet;

-- FIRST: how many days after the first visit it goes out.
ALTER TABLE customers.campaigns ADD COLUMN IF NOT EXISTS after_days INT4 CHECK (after_days BETWEEN 2 AND 30);
-- Whether it tells each customer what reward they have waiting.
ALTER TABLE customers.campaigns ADD COLUMN IF NOT EXISTS shows_reward BOOL NOT NULL DEFAULT false;

ALTER TABLE customers.campaigns DROP CONSTRAINT IF EXISTS check_audience;
ALTER TABLE customers.campaigns DROP CONSTRAINT IF EXISTS campaigns_audience;
ALTER TABLE customers.campaigns ADD CONSTRAINT campaigns_audience
  CHECK (audience IN ('ALL', 'NEW', 'OCCASIONAL', 'REGULAR', 'LAPSED', 'ONE', 'VISITS', 'FIRST'));
ALTER TABLE customers.campaigns DROP CONSTRAINT IF EXISTS first_says_when;
ALTER TABLE customers.campaigns ADD CONSTRAINT first_says_when CHECK ((audience = 'FIRST') = (after_days IS NOT NULL));
ALTER TABLE customers.campaigns DROP CONSTRAINT IF EXISTS automatic_has_a_moment;
ALTER TABLE customers.campaigns ADD CONSTRAINT automatic_has_a_moment
  CHECK (kind = 'ONCE' AND audience NOT IN ('VISITS', 'FIRST') OR kind = 'AUTOMATIC' AND audience IN ('LAPSED', 'VISITS', 'FIRST'));
