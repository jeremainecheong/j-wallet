# 0017. Prepaid money as a liability

Status: accepted (2026-12-29)

## Context

Shops sell gift cards, and deals such as "pay $50, get $55". In both, a customer pays now and buys later at the same shop.
That money is not the shop's income yet. If the books treat it as a sale, the shop can be paid out, close, and leave
customers holding nothing.

## Decision

One pack, `prepaid`, handles both. A credit is one row: its sale price (`paid`), its spending value (`value`), and the remaining
amount (`balance`, plus `held` for orders being paid right now).

- **It is a liability.** Each shop has a ledger account with purpose `prepaid`. It always equals `balance + held` over the
  shop's credits, which the integrity run checks. It is never paid out.
- **Selling is an ordinary order** (`orders.prepaid_kind`), paid by card or balance with the usual fee and one untaxed line.
  When it is paid, `prepaid_sold` moves the full value from the shop's pending money to that account. A deal's bonus is
  therefore the shop's own money, set aside at once.
- **Spending is a payment of its own**, method `PREPAID`, without a fee, beside the card's or balance's. `prepaid_spent`
  moves it back to pending. `orders.prepaid_amount` is the part covered; `Orders.due` is what is left, and the only amount
  a card, balance or funding plan may charge.
- **Reserved when a payment starts.** Putting a credit on an order reserves nothing. `Orders.claim!` holds it when a payment
  starts, `give_back!` frees it when that payment falls through.
- **Tax** is due when a credit is spent, on what it buys.
- **At checkout it is applied first**, automatically: at an order, a payment link or the till, the page counts everything this
  buyer can spend at the shop, with a switch to keep it for later. The browser does the sum to show it, core does it again
  (`UsePrepaid`) just before the payment, and a price other than the one shown is refused. That step also removes credit that
  another customer added to the order, so nobody pays with someone else's money.

Order of application: a discount code changes the price, prepaid money covers part of it, a reward covers part of the rest.

| Event | Effect |
| --- | --- |
| A purchase is refunded | Money first, then prepaid money, last used first |
| The sale is refunded | At most `balance × paid / value`, rounded down; takes the matching credit with it |
| That card refund fails | The credit comes back (`prepaid_restored`) |
| The sale is held for a fraud check | The credit is frozen until staff decide |
| The sale is disputed | The credit is frozen; back when the shop wins, `prepaid_cancelled` when it loses |

## Consequences

- A shop's payout is lower than its card sales in a week when it sells many gift cards. The payout page says so on a line
  of its own.
- A credit never expires. That is fairer, avoids rules that differ by state, and can be added later.
- Prepaid money cannot buy prepaid money, pay for a subscription, or take a discount code.
- Anything that adds up what customers paid must leave out `PREPAID` payments, or it counts the same money twice: once when
  the credit is sold and once when it is spent.
