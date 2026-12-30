-- The second half of 0530 and 0531: nothing uses these any more.
USE jwallet;

-- Rows that a version before 0531 wrote while it was being replaced were filled in by the trigger.
DROP TRIGGER IF EXISTS fill_in_journal ON funds.release_items;
-- safe: only the trigger called it
DROP FUNCTION IF EXISTS funds.fill_in_release_item_journal;
-- safe: every version since 0531 fills it in
ALTER TABLE funds.release_items ALTER COLUMN journal_id SET NOT NULL;

ALTER TABLE funds.release_items DROP CONSTRAINT IF EXISTS release_items_posting_id_fkey;
ALTER TABLE funds.payout_items DROP CONSTRAINT IF EXISTS payout_items_posting_id_fkey;
-- safe: a posting is found by its journal and id since the version that came with 0531, which has to be live first
DROP INDEX IF EXISTS ledger.postings@postings_id_key CASCADE;
-- safe: the same
DROP INDEX IF EXISTS ledger.postings@postings_of_journal;

-- safe: queries name payments_one_per_order_method since the version that came with 0530, which has to be live first
DROP INDEX IF EXISTS payments.payments@payments_one_success_per_order_method;
-- safe: no query names it, and the one above answers what it did
DROP INDEX IF EXISTS payments.payments@payments_by_order;
-- safe: payments_one_per_attempt (0530) keeps the same promise
DROP INDEX IF EXISTS payments.payments@payments_payment_attempt_id_key CASCADE;

-- safe: outcomes leave out payments from a wallet since the version that came with 0530, which has to be live first
DROP INDEX IF EXISTS risk.assessments@assessments_by_reference;
-- safe: the same
DROP INDEX IF EXISTS risk.assessments@assessments_by_order;

-- safe: the operations console finds journals through journals_about since the version that came with 0530
DROP INDEX IF EXISTS ledger.journals@journals_by_reference;
