-- Rewards on every way of paying: card payments and splits earn too, credit
-- can pay part of a card payment, and someone who paid without an account can
-- claim what they earned.
USE jwallet;

-- While a card is being charged, the reward it goes with is held: no longer
-- spendable, not yet used. A shop's rewards account holds the sum of its
-- members' positive credit plus what is held.
ALTER TABLE rewards.members ADD COLUMN IF NOT EXISTS held INT8 NOT NULL DEFAULT 0 CHECK (held >= 0);
ALTER TABLE payments.payment_attempts ADD COLUMN IF NOT EXISTS reward_amount INT8 NOT NULL DEFAULT 0 CHECK (reward_amount >= 0);

-- What a reward covered beside a card is a payment of its own, so that a CARD
-- payment is always exactly what Stripe charged. A payment from a balance
-- keeps its reward inside.
ALTER TABLE payments.payments DROP CONSTRAINT IF EXISTS check_method;
ALTER TABLE payments.payments ADD CONSTRAINT check_method CHECK (method IN ('WALLET', 'CARD', 'PREPAID', 'REWARD'));
ALTER TABLE payments.payments DROP CONSTRAINT IF EXISTS payment_method_source;
ALTER TABLE payments.payments ADD CONSTRAINT payment_method_source CHECK (
  (method = 'WALLET' AND wallet_id IS NOT NULL) OR (method = 'CARD' AND payment_attempt_id IS NOT NULL)
  OR (method = 'PREPAID' AND fee = 0) OR (method = 'REWARD' AND reward_amount = amount AND fee = 0)
);

-- A visit nobody has claimed yet has no member. It earned nothing so far:
-- what it is worth is worked out when it is claimed.
ALTER TABLE rewards.visits ALTER COLUMN member_id DROP NOT NULL;
ALTER TABLE rewards.visits ADD COLUMN IF NOT EXISTS claim_until TIMESTAMPTZ;
-- Waits for whoever signs in with this address. Removed once claimed or too late.
ALTER TABLE rewards.visits ADD COLUMN IF NOT EXISTS claim_email STRING;
-- What a dispute has taken back from the shop, so its reward is off until the shop wins.
ALTER TABLE rewards.visits ADD COLUMN IF NOT EXISTS disputed INT8 NOT NULL DEFAULT 0 CHECK (disputed BETWEEN 0 AND paid);
CREATE INDEX IF NOT EXISTS visits_kept_for ON rewards.visits (claim_email) WHERE claim_email IS NOT NULL;
CREATE INDEX IF NOT EXISTS visits_to_claim ON rewards.visits (claim_until) WHERE claim_until IS NOT NULL;
