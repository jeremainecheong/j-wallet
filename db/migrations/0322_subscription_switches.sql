-- Moving from one of a shop's plans to another. The terms of a plan still never
-- change; what changes is which plan somebody is on, because they said so.
USE jwallet;

-- Whether members of the shop's other plans are offered this one. Off unless
-- the shop says so: a plan can be known only to those who have its link.
ALTER TABLE subscriptions.plans ADD COLUMN IF NOT EXISTS switchable BOOL NOT NULL DEFAULT false;

-- The plan that begins when period_end comes.
ALTER TABLE subscriptions.subscriptions ADD COLUMN IF NOT EXISTS next_plan_id UUID REFERENCES subscriptions.plans (id);
CREATE INDEX IF NOT EXISTS subscriptions_by_next_plan ON subscriptions.subscriptions (next_plan_id) WHERE next_plan_id IS NOT NULL;

-- The plan a charge pays for. When it is not the subscription's own, paying it is
-- what makes the switch. Empty on charges from before this migration.
ALTER TABLE subscriptions.charges ADD COLUMN IF NOT EXISTS plan_id UUID REFERENCES subscriptions.plans (id);
-- Taken off the price: what was paid for the plan before and not used up.
ALTER TABLE subscriptions.charges ADD COLUMN IF NOT EXISTS credit INT8 NOT NULL DEFAULT 0 CHECK (credit >= 0);
