# 0006. Stripe Connect separate charges and transfers, manual payouts

Status: accepted (2026-12-06)

## Decision

- Stripe in sandbox mode is the only external rail. No real money moves.
- Buyer charges land in the platform's Stripe balance. The ledger decides when a merchant's money is
  available; only then does J-Wallet create a Transfer to the merchant's connected account, and a
  Payout from it on J-Wallet's schedule (connected accounts use manual payouts).
- Stripe supplies evidence and executes instructions: card authorization and capture, KYC/KYB
  verification, transfers and payouts. J-Wallet owns orders, the funding plan, the ledger, balances,
  holds and reserves, payout timing, dispute cases and reconciliation.
- The buyer wallet's stored value exists only in J-Wallet's ledger (test money backed by the sandbox
  platform balance). P2P transfers and balance-funded purchases never call Stripe.

## Consequences

- J-Wallet can model holds, rolling reserves and negative balances itself, which destination charges
  would hand to Stripe.
- Sandbox limits shape the design: 25 requests per second, and a read allocation that makes webhooks
  the primary signal and paged list endpoints the reconciliation source.
