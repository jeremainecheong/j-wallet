# 0011. Bank top-ups: part of the money is usable at once, and a returned payment is owed

Status: accepted (2026-12-29)

## Context

A $50 card top-up costs us about $1.75 and earns 75 cents when it is spent. The same money from a US bank
account costs 40 cents. But a bank debit (ACH, through Stripe) is a request, not a payment: the answer takes
four business days, and the bank can take the money back even after saying yes. Waiting four days for a coffee
is a feature nobody uses. Handing over everything at once is an invitation to link an empty account.

## Decision

**What can be spent, and when.** When Stripe has sent the debit, a verified buyer gets up to $100 of it at
once, and up to $500 after their first bank top-up has arrived. That is the total that may be outstanding, not
a limit per top-up. The rest is added when the money arrives. Everyone else waits. The limit counts what is
outstanding from the wallet and from the bank account together, so three wallets on one account share one limit.

**Money given ahead stays in the shop.** It pays for purchases and cannot be sent to another person: sending
it on is how a bounced payment turns into cash.

**When a payment comes back**, the advance is taken from the wallet. What the wallet cannot cover becomes a debt
of that wallet, never a negative balance. The next money that arrives pays it first. While something is owed,
and for 90 days after any return to the wallet or the account, nothing is given ahead; automatic top-ups pause; and an account whose bank
said "closed", "no such account" or "not authorised" is never debited again, by anyone.

**The books.** Two accounts hold the difference between promised and paid:

| Moment | Entries (A the amount, F what was given ahead) |
| --- | --- |
| Sent to the bank | `bank_in_transit` −F, wallet +F |
| Arrived | `stripe_pending` −A, `bank_in_transit` +F, wallet +(A − F) |
| Bounced | `bank_in_transit` +F, wallet −(what it has), `owed` −(the rest) |
| Taken back after it arrived | `dispute_losses` +A, wallet −(what it has), `owed` −(the rest) |

So `bank_in_transit` always equals the advances of top-ups still on their way, which the monitor checks each
minute, and `owed` equals `wallet.debts`.

**The same machinery as cards.** A bank top-up is a payment attempt with `method = 'BANK'` and one new status,
`PROCESSING`. `PaymentWorkflow` waits for the webhook and also asks Stripe every six hours; the recovery sweep
and reconciliation cover it like any other payment. Stripe reports a late return as a dispute that is already
lost, so it arrives the way disputes do.

**Automatic top-ups** are a rule in core ("below 50, add 100, at most 500 in 30 days") and a schedule that looks
every minute. A rule fires at most once in 20 hours, counts money already on its way as if it had arrived, and
emails the buyer each time.

**Limits**: at least $1; five on their way at once; three accounts per buyer; three buyers per account; and the
wallet limits every top-up has. Accounts Stripe cannot confirm at once are refused, since test deposits would take
days before the first top-up.

**Bank over card** is one switch that starts on the bank for those who have one linked, with the arrival date
beside it. Cards stay one tap away and nothing interrupts anyone to suggest a bank.

## Alternatives

- *Credit nothing until it arrives.* No risk, and no reason to use it over a card.
- *Credit everything at once.* The loss on a bad account is then whatever the person asks for.
- *Let the balance go negative.* Every reader of a balance would have to handle it, and the ledger's rule that a
  wallet cannot be overdrawn is what stops two requests spending the same money.
- *Stripe's faster settlement or balance checks.* Worth buying with real volume; they change the numbers above and
  nothing else.

## Consequences

- The most one new wallet can cost us is $100 and Stripe's $4 return fee; a trusted one $500. A payment taken back
  after it arrived can cost its full amount and $15, because that money was the buyer's to spend.
- Debts are collected only from money that arrives. Writing one off is a manual journal for now.
- The wallet page links Stripe's test accounts by name. Real accounts need Stripe Financial Connections in the
  browser, which produces the same payment method id that `linkBankAccount` takes.
- US dollars and US accounts only.
