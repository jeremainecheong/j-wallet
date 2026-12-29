-- Automatic top-ups can come from a saved card as well as from a bank account.
USE jwallet;

ALTER TABLE wallet.auto_topups ADD COLUMN IF NOT EXISTS card_id UUID REFERENCES identity.saved_payment_methods (id);
ALTER TABLE wallet.auto_topups ALTER COLUMN bank_account_id DROP NOT NULL;
ALTER TABLE wallet.auto_topups ADD CONSTRAINT IF NOT EXISTS auto_topups_source CHECK ((bank_account_id IS NULL) != (card_id IS NULL));

-- A card top-up can now be automatic.
ALTER TABLE wallet.topups ADD CONSTRAINT IF NOT EXISTS topups_source CHECK (
  (method = 'CARD' AND bank_account_id IS NULL AND advanced = 0) OR (method = 'BANK' AND bank_account_id IS NOT NULL));
ALTER TABLE wallet.topups DROP CONSTRAINT IF EXISTS topups_method;
