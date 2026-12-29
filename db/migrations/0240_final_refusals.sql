-- A refusal is final for its idempotency key.
--
-- A request that was refused used to leave no trace, so the same key could
-- still succeed later. Say a buyer sends money, the connection drops, and the
-- retry is told "not enough money". The first copy may still be on its way.
-- If money arrived before it did, it went through: the buyer had been told no,
-- and had perhaps sent the money again. Core now writes REFUSED under the key,
-- and every later copy gets the same no.
--
-- The previous version of core never writes REFUSED and fails a retry of a key
-- that has it, without moving money, so the two can run side by side.
USE jwallet;

ALTER TABLE integration.idempotency_requests
  ADD CONSTRAINT IF NOT EXISTS idempotency_requests_status CHECK (status IN ('IN_PROGRESS', 'DONE', 'REFUSED'));
ALTER TABLE integration.idempotency_requests DROP CONSTRAINT IF EXISTS check_status;
