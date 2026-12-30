------------------------------ MODULE Requests ------------------------------
(***************************************************************************)
(* Every request that moves money inside jwallet: a transfer, a payment,   *)
(* a refund. Copies of a request get lost, arrive late or arrive twice,    *)
(* and core can die between any two steps.                                 *)
(*                                                                         *)
(* One step here is one database transaction in core, as in                *)
(*   Idempotency.settle    ruby/core/packs/integration/app/public/         *)
(*   Ledger.post           ruby/core/packs/ledger/                         *)
(*   Wallet::Transfer, Payments::WalletPayment, Refunds::Create            *)
(* That a transaction is one step is assumed, not proven: it is what       *)
(* CockroachDB promises (SERIALIZABLE), and `make torture` tests it.       *)
(***************************************************************************)
EXTENDS Integers, FiniteSets

CONSTANTS
  Wallets, Shop,
  Requests,       \* names; What[r] says what each one asks for
  What,           \* [kind, from, to, order, amount]
  Start,          \* [Wallets -> Nat], what each wallet holds at first
  Copies,         \* how many times one request may be sent
  Losses,         \* how many messages or handlers may be lost in all
  Broken          \* "nothing", or the name of a mistake to make on purpose

VARIABLES
  balance,        \* [Wallets \cup {Shop} -> Int]
  key,            \* [Requests -> {"unused", "done", "refused"}]: integration.idempotency_requests
  copies,         \* [Requests -> [Places -> how many copies of it are there]]. Copies are alike, so counting is enough
  seen,           \* what a copy read of the books before it wrote (only when Broken = "stale_read")
  told,           \* [Requests -> set of answers the client heard]
  effects,        \* [Requests -> how many times it moved money]
  lost

vars == <<balance, key, copies, seen, told, effects, lost>>

\* Where a copy of a request can be: on its way to core, between core's steps, or an answer on its way back.
Places == {"sent", "read", "worked", "refusing", "yes", "no", "over"}
Accounts == Wallets \cup {Shop}
RECURSIVE Sum(_, _)
Sum(f, S) == IF S = {} THEN 0 ELSE LET x == CHOOSE x \in S : TRUE IN f[x] + Sum(f, S \ {x})

Orders == {What[r].order : r \in {q \in Requests : What[q].kind # "transfer"}}
Of(kind, o) == {r \in Requests : What[r].kind = kind /\ What[r].order = o}
Paid(o) == Sum([r \in Of("pay", o) |-> effects[r] * What[r].amount], Of("pay", o))
Refunded(o) == Sum([r \in Of("refund", o) |-> effects[r] * What[r].amount], Of("refund", o))

\* What the transaction checks after it has its locks, given balances b.
Allowed(r, b, paid, refunded) ==
  LET q == What[r] IN
  CASE q.kind = "transfer" -> Broken = "no_floor" \/ b[q.from] >= q.amount
    [] q.kind = "pay"      -> (Broken = "no_floor" \/ b[q.from] >= q.amount) /\ paid[q.order] = 0
    [] q.kind = "refund"   -> refunded[q.order] + q.amount <= paid[q.order]

\* A refund may take the shop below zero: it then owes the platform.
Moved(r, b) == [b EXCEPT ![What[r].from] = @ - What[r].amount, ![What[r].to] = @ + What[r].amount]

Now == [b |-> balance, paid |-> [o \in Orders |-> Paid(o)], refunded |-> [o \in Orders |-> Refunded(o)]]
Nothing == [b |-> [a \in Accounts |-> 0], paid |-> [o \in Orders |-> 0], refunded |-> [o \in Orders |-> 0]]

Init ==
  /\ balance = [a \in Accounts |-> IF a \in Wallets THEN Start[a] ELSE 0]
  /\ key = [r \in Requests |-> "unused"]
  /\ copies = [r \in Requests |-> [p \in Places |-> 0]]
  /\ seen = [r \in Requests |-> Nothing]
  /\ told = [r \in Requests |-> {}]
  /\ effects = [r \in Requests |-> 0]
  /\ lost = 0

Move(r, here, there) ==
  copies[r][here] > 0 /\ copies' = [copies EXCEPT ![r] = [@ EXCEPT ![here] = @ - 1, ![there] = @ + 1]]

\* The client sends until it has an answer. Copies sent before that stay under way.
Send(r) ==
  /\ told[r] = {} /\ Sum(copies[r], Places) < Copies
  /\ copies' = [copies EXCEPT ![r]["sent"] = @ + 1]
  /\ UNCHANGED <<balance, key, seen, told, effects, lost>>

\* What core knows of the books: the present, or with "stale_read" what it read before.
View(r) == IF Broken = "stale_read" THEN seen[r] ELSE Now
Arrived == IF Broken = "stale_read" THEN "read" ELSE "sent"

Read(r) ==
  /\ Broken = "stale_read" /\ Move(r, "sent", "read")
  /\ seen' = [seen EXCEPT ![r] = Now]
  /\ UNCHANGED <<balance, key, told, effects, lost>>

\* Idempotency.settle, first transaction: claim the key, do the work, store the answer.
Run(r) ==
  /\ copies[r][Arrived] > 0
  /\ UNCHANGED <<seen, told, lost>>
  /\ LET v == View(r)
         fresh == key[r] = "unused" \/ (Broken = "no_key" /\ key[r] = "done") IN
     IF ~fresh THEN
       /\ Move(r, Arrived, IF key[r] = "done" THEN "yes" ELSE "no")
       /\ UNCHANGED <<balance, key, effects>>
     ELSE IF Allowed(r, v.b, v.paid, v.refunded) THEN
       /\ balance' = Moved(r, balance)
       /\ effects' = [effects EXCEPT ![r] = @ + 1]
       /\ IF Broken = "key_later"
          THEN Move(r, Arrived, "worked") /\ UNCHANGED key
          ELSE Move(r, Arrived, "yes") /\ key' = [key EXCEPT ![r] = "done"]
     ELSE
       \* Rolled back, the claim on the key with it.
       /\ Move(r, Arrived, IF Broken = "forgotten_refusal" THEN "no" ELSE "refusing")
       /\ UNCHANGED <<balance, key, effects>>

\* Only with Broken = "key_later": the key is stored in a transaction of its own.
StoreKey(r) ==
  /\ Move(r, "worked", "yes")
  /\ key' = [key EXCEPT ![r] = "done"]
  /\ UNCHANGED <<balance, seen, told, effects, lost>>

\* Idempotency.settle, second transaction: make the refusal final, unless another copy was faster.
Refuse(r) ==
  /\ IF key[r] = "unused"
     THEN key' = [key EXCEPT ![r] = "refused"] /\ Move(r, "refusing", "no")
     ELSE Move(r, "refusing", "sent") /\ UNCHANGED key
  /\ UNCHANGED <<balance, seen, told, effects, lost>>

Hear(r) ==
  \E answer \in {"yes", "no"} :
    /\ Move(r, answer, "over")
    /\ told' = [told EXCEPT ![r] = @ \cup {answer}]
    /\ UNCHANGED <<balance, key, seen, effects, lost>>

\* The request is lost, core dies on it, or the answer is lost, which also covers a commit whose outcome
\* core itself never learned. For safety this adds nothing, because a copy may always stay where it is
\* for good; it matters for EverybodyIsAnswered.
Lose(r) ==
  /\ lost < Losses /\ lost' = lost + 1
  /\ \E place \in Places \ {"over"} : Move(r, place, "over")
  /\ UNCHANGED <<balance, key, seen, told, effects>>

Serve(r) == Read(r) \/ Run(r) \/ StoreKey(r) \/ Refuse(r) \/ Hear(r)
Next == \E r \in Requests : Send(r) \/ Serve(r) \/ Lose(r)

Spec == Init /\ [][Next]_vars /\ \A r \in Requests : WF_vars(Send(r)) /\ WF_vars(Serve(r))

-----------------------------------------------------------------------------
NoMoneyMadeOrLost == Sum(balance, Accounts) = Sum(Start, Wallets)
NoWalletBelowZero == \A w \in Wallets : balance[w] >= 0
MovedAtMostOnce   == \A r \in Requests : effects[r] <= 1
YesIsTrue         == \A r \in Requests : "yes" \in told[r] => effects[r] = 1
\* Checked in every state, so also in every later one: told no, it never happens.
NoIsFinal         == \A r \in Requests : "no" \in told[r] => effects[r] = 0
OneAnswer         == \A r \in Requests : Cardinality(told[r]) <= 1
PaidOnce          == \A o \in Orders : Cardinality({r \in Of("pay", o) : effects[r] > 0}) <= 1
RefundsWithinPaid == \A o \in Orders : Refunded(o) <= Paid(o)

\* Whoever keeps asking gets an answer, if fewer messages are lost than one may send.
EverybodyIsAnswered == \A r \in Requests : <>(told[r] # {})
=============================================================================
