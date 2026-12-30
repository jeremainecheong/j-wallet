----------------------------- MODULE RequestsMC -----------------------------
\* Small worlds for Requests: enough to make every pair of requests race for the same money.
EXTENDS Requests

CONSTANTS a, b, shop, t1, t2, t3, p1, p2, r1, r2, order

ShopTold(kind, from, to, o, amount) == [kind |-> kind, from |-> from, to |-> to, order |-> o, amount |-> amount]
All == [r \in {t1, t2, t3, p1, p2, r1, r2} |->
  CASE r = t1 -> ShopTold("transfer", a, b, order, 2)
    [] r = t2 -> ShopTold("transfer", b, a, order, 3)
    [] r = t3 -> ShopTold("transfer", a, b, order, 1)
    [] r = p1 -> ShopTold("pay", a, shop, order, 2)
    [] r = p2 -> ShopTold("pay", b, shop, order, 2)
    [] r = r1 -> ShopTold("refund", shop, a, order, 2)
    [] r = r2 -> ShopTold("refund", shop, a, order, 1)]
MCWhat == [r \in Requests |-> All[r]]
MCStart == [w \in Wallets |-> 2]
=============================================================================
