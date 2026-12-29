-- Stripe events name a card payment by its PaymentIntent. Without an index
-- every refund, dispute and settlement line that arrives reads all payments.
USE jwallet;

CREATE INDEX IF NOT EXISTS payments_by_intent ON payments.payments (stripe_payment_intent_id)
  WHERE stripe_payment_intent_id IS NOT NULL;
