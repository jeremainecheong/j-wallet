# stripe_fake

A stateful fake of the Stripe endpoints J-Wallet uses (PaymentIntents, Refunds, Transfers, Payouts,
Accounts, Events) with scripted faults: commit-then-drop, out-of-order events, late settlement.
Added in phase 3.
