# Bank top-ups

A bank confirms after four business days, and can reverse the payment for 60 days after that. A verified buyer may use part of the
amount immediately, at shops only. This is an advance, funded by us until the bank pays. [ADR
0011](../architecture/0011-bank-top-ups.md) has the rules.

## BankAdvancesMismatch

**Means.** The advances of pending top-ups no longer equal the ledger account that holds them, so a top-up was credited, cleared
or returned without the matching entry.

**Confirm.**

```sql
SELECT sum(advanced) FROM wallet.topups WHERE method = 'BANK' AND status = 'PENDING';
SELECT id, status, amount, advanced, advance_journal_id, journal_id, return_journal_id FROM wallet.topups
 WHERE method = 'BANK' ORDER BY created_at DESC LIMIT 50;
```

**Do.** Each top-up with `advanced > 0` needs an `advance_journal_id`, and once it ended a `journal_id` or
`return_journal_id`. Find the one that lacks it, then the change that caused it. The correction is a journal posted by core, never SQL.

## BankTopupOverdue

**Means.** The arrival date shown to a buyer passed two days ago. They may have spent a part of the money already.

**Confirm.** `SELECT t.id, t.expected_on, a.id AS attempt_id, a.status, a.stripe_payment_intent_id FROM wallet.topups t JOIN payments.payment_attempts a ON a.id = t.payment_attempt_id WHERE t.method = 'BANK' AND t.status = 'PENDING' ORDER BY t.expected_on;`

**Do.** Look the PaymentIntent up in Stripe. `processing`: the bank is slow; write to the buyer after a week. `succeeded` or
`requires_payment_method`: we missed the result. The payment's workflow (`card-payment-<attempt id>`) reads Stripe every six hours
and `recovery-sweep` restarts it if it is gone, so find why neither worked. Do not start a second top-up for the buyer.

## BankReturnsSpike

**Means.** At least five top-ups came back in a week, and more than one in twenty. Each costs $4 at Stripe ($15 when it comes back
late), and the buyer owes the part of the advance already spent. Above about 3% Stripe starts asking questions.

**Confirm.** `SELECT return_code, count(*), sum(amount), sum(shortfall) FROM wallet.topups WHERE returned_at > now() - INTERVAL '7 days' GROUP BY 1 ORDER BY 2 DESC;`

**Do.** `insufficient_funds` spread over many buyers is normal; many new buyers with large shortfalls is fraud. Stop a buyer with
`bin/restrict stop buyer <id> top_up <reason> <you>`. To stop advances for everyone, lower the limits in
`ruby/core/packs/funding/app/services/bank_topups/policy.rb` and deploy; pending top-ups are not affected.

## What a buyer owes

When a top-up is returned and the wallet no longer has the money, the remainder is a debt (`wallet.debts`), and:

- the next card top-up or money received pays it first;
- until then the buyer cannot send money or top up from a bank. They can still pay shops by card;
- we do not contact the buyer or charge their card for it. Writing a debt off needs a journal from core; there is no command for
  it yet.
