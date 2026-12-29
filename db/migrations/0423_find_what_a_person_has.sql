-- What somebody has, for a copy of it and for deleting it. The last three are for foreign keys: deleting a card
-- or an identity check looks for whatever still points at it.
USE jwallet;

CREATE INDEX IF NOT EXISTS schedules_to_wallet ON wallet.schedules (to_wallet_id) WHERE to_wallet_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS budgets_by_wallet ON wallet.budgets (wallet_id);
CREATE INDEX IF NOT EXISTS request_blocks_by_requester ON wallet.request_blocks (requester_id);
CREATE INDEX IF NOT EXISTS bank_accounts_of_buyer ON identity.bank_accounts (buyer_id, created_at DESC);
CREATE INDEX IF NOT EXISTS deletions_by_buyer ON personal_data.deletions (buyer_id);
CREATE INDEX IF NOT EXISTS passkey_challenges_by_buyer ON identity.passkey_challenges (buyer_id) WHERE buyer_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS buyer_tiers_by_check ON identity.buyer_tiers (check_id) WHERE check_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS auto_topups_by_card ON wallet.auto_topups (card_id) WHERE card_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS subscriptions_by_card ON subscriptions.subscriptions (card_id) WHERE card_id IS NOT NULL;
