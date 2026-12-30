-- A busy shop's report no longer adds up the whole day so far each time
-- somebody opens it: the hours that are over are worked out once, like days.
USE jwallet;

-- How far the first day after built_through is worked out, always to a full
-- hour of the shop's clock. The rows are thrown away and made again, from the
-- ledger, when the day is over.
ALTER TABLE reports.shops ADD COLUMN IF NOT EXISTS today_to TIMESTAMPTZ;
-- When somebody last waited for such hours. While that is recent, they are made before anybody asks.
ALTER TABLE reports.shops ADD COLUMN IF NOT EXISTS read_at TIMESTAMPTZ;

-- Who is working the shop out, and until when nobody else may. It takes the
-- place of a lock held while the ledger is read.
ALTER TABLE reports.shops ADD COLUMN IF NOT EXISTS taken_by UUID;
ALTER TABLE reports.shops ADD COLUMN IF NOT EXISTS taken_until TIMESTAMPTZ;
