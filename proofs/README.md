# The money rules, in TLA+

Each file describes one part of jwallet as steps that can happen in any order, and what must hold after every one of them.
[TLC](https://github.com/tlaplus/tlaplus) tries all orders. What that proves and what it does not: [docs/correctness.md](../docs/correctness.md).

| File | The code it describes |
| --- | --- |
| `Requests.tla` (`RequestsMC.tla` has the small worlds) | `Idempotency.settle`, `Ledger.post`, transfers, wallet payments and refunds in `ruby/core/packs` |
| `CardPayments.tla` | `PaymentWorkflow`, `Payments::CardPayments` |
| `Payouts.tla` | `PayoutWorkflow`, `Payouts::Claim` and `::Transitions`, `ruby/stripe_bridge` |
| `Batches.tla` | `GroupCommit`, `Payments::PaymentGroup` and `Idempotency::Batch`: many payments in one transaction |
| `Moves.tla` | `Placement::Gate`, `::Switch`, `::Copy` and `::Caretaker`: moving a shop to another database cluster |

`make prove` checks everything in about a minute and needs Java 11. It downloads TLC once and compares its checksum.
`proofs/check.py --show payouts` prints the steps that lead to each fault.

**Changing how money moves?** Change the model first. If the new step has a way to go wrong, add it to `Broken` and to `MISTAKES` in
`check.py`: a model that cannot see the mistake is no use.
