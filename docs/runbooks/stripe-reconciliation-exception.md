# A Stripe reconciliation exception

`stripe_match` runs compare our captures, refunds, transfers and payouts with Stripe's balance
transactions and payouts. Each unexplained item is one open row in `recon.exceptions` (`source` set),
refreshed by every run that still sees it. Recon never fixes anything: it records evidence, and a
person decides.

## Read the row

- `kind`, `source`, `reference` (`capture:pi_...`, `refund:re_...`, `transfer:tr_...`, `payout:po_...`,
  `other:txn_...`), `amount_minor`, `currency`, `opened_at` (age), `owner`.
- `detail.reasons` says why; `detail.internal` and `detail.stripe` hold both sides' records, with our
  `journal_id` and Stripe's `txn_`/`po_` id.

## By kind

| Kind | Usually means | Do | Do not |
| --- | --- | --- | --- |
| `missing_external` | We recorded money Stripe has no record of: a call lost after we wrote, or a pending refund with no `re_` yet. | Look the reference up in the Stripe dashboard (test mode). If Stripe never did it, reverse our journal with a linked correcting journal through core. | Re-send the charge, refund, transfer or payout "to be safe". |
| `missing_internal` | Stripe moved money we did not record: a webhook never applied, or a dashboard action. | Find the event in `integration.stripe_events`; re-apply it through core if it is unapplied. | Insert ledger rows by hand. |
| `mismatch` | Amount, currency or status differs, or two of our records share one Stripe reference. | Compare `expected_amount` and `actual_amount`; for status, re-read the object at Stripe and apply it through core. | Edit the amount on either side. |

## Close it

Set `resolution` (e.g. `corrected`, `stripe_error`, `accepted`), `resolved_by`, `resolved_at = now()` and a `note`.
Recon closes rows itself only with `matched_later`, when the counterpart turns up in a later run, and never
reopens a row a person closed.
