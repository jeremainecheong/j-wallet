-- The postings of a journal are written together and read together, so the table itself is now
-- in that order, and needs neither an index by journal nor one by id. A payment has at least
-- four postings, so this is two entries fewer for each of them. 0532 drops the two indexes.
USE jwallet;

-- Keeps the old primary key as the unique index postings_id_key.
ALTER TABLE ledger.postings ALTER PRIMARY KEY USING COLUMNS (journal_id, id);

-- Whoever points at a posting now also says which journal it is in. payout_items did already.
ALTER TABLE funds.release_items ADD COLUMN IF NOT EXISTS journal_id UUID;

-- The version before this one does not fill it in. Until 0532 the database does.
CREATE OR REPLACE FUNCTION funds.fill_in_release_item_journal() RETURNS TRIGGER LANGUAGE PLpgSQL AS $$
BEGIN
  IF (NEW).journal_id IS NULL THEN
    NEW.journal_id := (SELECT journal_id FROM ledger.postings WHERE id = (NEW).posting_id);
  END IF;
  RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS fill_in_journal ON funds.release_items;
CREATE TRIGGER fill_in_journal BEFORE INSERT ON funds.release_items
  FOR EACH ROW EXECUTE FUNCTION funds.fill_in_release_item_journal();

-- The rows there are, 10,000 at a time, each lot in a transaction of its own.
CREATE OR REPLACE PROCEDURE funds.fill_in_release_item_journals() LANGUAGE PLpgSQL AS $$
DECLARE
  done UUID := '00000000-0000-0000-0000-000000000000';
  page_end UUID;
BEGIN
  LOOP
    SELECT max(posting_id) INTO page_end FROM
      (SELECT posting_id FROM funds.release_items WHERE posting_id > done ORDER BY posting_id LIMIT 10000) AS page;
    EXIT WHEN page_end IS NULL;
    UPDATE funds.release_items AS i SET journal_id = p.journal_id FROM ledger.postings@postings_id_key AS p
     WHERE i.posting_id > done AND i.posting_id <= page_end AND i.journal_id IS NULL AND p.id = i.posting_id;
    COMMIT;
    done := page_end;
  END LOOP;
END $$;
CALL funds.fill_in_release_item_journals();
DROP PROCEDURE IF EXISTS funds.fill_in_release_item_journals;

ALTER TABLE funds.release_items ADD CONSTRAINT IF NOT EXISTS release_items_posting_fkey
  FOREIGN KEY (journal_id, posting_id) REFERENCES ledger.postings (journal_id, id);
ALTER TABLE funds.payout_items ADD CONSTRAINT IF NOT EXISTS payout_items_posting_fkey
  FOREIGN KEY (journal_id, posting_id) REFERENCES ledger.postings (journal_id, id);
