# TLA+ models of the money rules

Each file models one part of jwallet as steps that can happen in any order, with the invariants that must hold after every step.
[TLC](https://github.com/tlaplus/tlaplus) checks all orders. What that proves and what it does not:
[docs/correctness.md](../docs/correctness.md).

| File | The code it models |
| --- | --- |
| `Requests.tla` (`RequestsMC.tla` has the small configurations) | `Idempotency.settle`, `Ledger.post`, transfers, wallet payments and refunds in `ruby/core/packs` |
| `CardPayments.tla` | `PaymentWorkflow`, `Payments::CardPayments` |
| `Payouts.tla` | `PayoutWorkflow`, `Payouts::Claim` and `::Transitions`, `ruby/stripe_bridge` |
| `Batches.tla` | `GroupCommit`, `Payments::PaymentGroup` and `Idempotency::Batch`: many payments in one transaction |
| `Moves.tla` | `Placement::Gate`, `::Switch`, `::Copy` and `::Caretaker`: moving a shop to another database cluster |

`make prove` checks everything in about a minute and needs Java 11. It downloads TLC once and compares its checksum.
`proofs/check.py --show payouts` prints the steps that lead to each fault.

**When you change how money moves,** change the model first. If the new step can fail in a new way, add that fault to `Broken` and
to `MISTAKES` in `check.py`, so that the model is known to detect it.
