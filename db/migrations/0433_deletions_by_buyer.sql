-- The privacy page asks for a customer's latest request to delete their account.
USE jwallet;

CREATE INDEX IF NOT EXISTS deletions_by_buyer ON personal_data.deletions (buyer_id, requested_at DESC);
