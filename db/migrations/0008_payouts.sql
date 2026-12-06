-- Merchant payouts. J-Wallet decides when a merchant is paid: a payout moves
-- the merchant's whole available balance to payout_in_transit in one journal
-- (the completion marker for reporting), then a Stripe Transfer to the
-- connected account and a manual Stripe Payout from it carry the money out.
-- Settlement and release happen only on evidence from Stripe.
USE jwallet;

CREATE TABLE IF NOT EXISTS funds.payouts (
  id                  UUID PRIMARY KEY,
  merchant_id         UUID NOT NULL REFERENCES onboarding.merchants (id),
  stripe_account_id   STRING NOT NULL,
  amount              INT8 NOT NULL CHECK (amount > 0),
  currency            STRING(3) NOT NULL,
  status              STRING NOT NULL DEFAULT 'PENDING'
                      CHECK (status IN ('PENDING', 'TRANSFERRED', 'PAID', 'FAILED', 'RELEASED')),
  -- Manifest for the completion check: how many available-account postings
  -- the payout claimed (funds.payout_items).
  component_count     INT4 NOT NULL CHECK (component_count > 0),
  -- available -> payout_in_transit.
  journal_id          UUID NOT NULL UNIQUE REFERENCES ledger.journals (id),
  -- Transfer leg: platform Stripe balance -> connected account balance.
  stripe_transfer_id  STRING UNIQUE,
  transfer_journal_id UUID UNIQUE REFERENCES ledger.journals (id),
  transferred_at      TIMESTAMPTZ,
  -- Payout leg: connected account balance -> merchant's bank.
  stripe_payout_id    STRING UNIQUE,
  settle_journal_id   UUID UNIQUE REFERENCES ledger.journals (id),
  paid_at             TIMESTAMPTZ,
  -- Failure: a payout that failed (even after paid) is returned to the
  -- connected account, reversed back to the platform and released.
  failure_code        STRING,
  return_journal_id   UUID UNIQUE REFERENCES ledger.journals (id),
  failed_at           TIMESTAMPTZ,
  stripe_reversal_id  STRING UNIQUE,
  release_journal_id  UUID UNIQUE REFERENCES ledger.journals (id),
  released_at         TIMESTAMPTZ,
  created_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
  INDEX payouts_by_merchant (merchant_id, created_at),
  INDEX payouts_by_status (status, created_at)
);

-- The components a payout pays out: each posting on the merchant's available
-- account, claimed by exactly one payout. Following posting -> journal ->
-- reference explains a payout by the releases (and through them the payments
-- and fees), holds and refunds behind it.
CREATE TABLE IF NOT EXISTS funds.payout_items (
  posting_id UUID PRIMARY KEY REFERENCES ledger.postings (id),
  payout_id  UUID NOT NULL REFERENCES funds.payouts (id),
  journal_id UUID NOT NULL REFERENCES ledger.journals (id),
  amount     INT8 NOT NULL,
  INDEX payout_items_by_payout (payout_id)
);
