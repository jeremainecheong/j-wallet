---------------------------- MODULE CardPayments ----------------------------
(***************************************************************************)
(* Paying one order by card, where the buyer may try again with another    *)
(* card or from the wallet after a decline. Stripe's news comes twice: as  *)
(* answers to the workflow, and as webhooks that show an older picture, in *)
(* any order. A declined PaymentIntent can still be paid from a page left  *)
(* open, until it is cancelled.                                            *)
(*                                                                         *)
(*   PaymentWorkflow          ruby/orchestrator/.../workflows/payment.rb   *)
(*   Payments::StateMachine   ruby/core/packs/payments/                    *)
(***************************************************************************)
EXTENDS Integers, FiniteSets, Sequences

CONSTANTS
  Attempts,       \* names of card attempts, each with its own PaymentIntent
  Tries,          \* how many calls to Stripe may be given up on, in all
  Crashes,        \* how often a workflow may be lost and started again
  Broken

VARIABLES
  order,          \* "CREATED", "APPROVED" (a card attempt has it) or "COMPLETED"
  attempt,        \* core's payment_attempts.status
  wallet,         \* was the order paid from the wallet?
  intent,         \* Stripe's PaymentIntent
  news,           \* webhooks on their way: <<attempt, the picture they show>>
  wire,           \* creates given up on that may still reach Stripe
  step, picture,  \* the workflow of each attempt, and what it was last told
  tries, crashes

vars == <<order, attempt, wallet, intent, news, wire, step, picture, tries, crashes>>
Ended == {"CAPTURED", "DECLINED", "CANCELED"}

Init ==
  /\ order = "CREATED" /\ wallet = FALSE
  /\ attempt = [a \in Attempts |-> "NONE"] /\ intent = [a \in Attempts |-> "none"]
  /\ news = {} /\ wire = {}
  /\ step = [a \in Attempts |-> "none"] /\ picture = [a \in Attempts |-> "none"]
  /\ tries = 0 /\ crashes = 0

Go(a, s) == step' = [step EXCEPT ![a] = s]
Told(a, p) == picture' = [picture EXCEPT ![a] = p]
Now(a, state) == intent' = [intent EXCEPT ![a] = state] /\ news' = news \cup {<<a, state>>}

-----------------------------------------------------------------------------
\* Core.

\* CardPayments.start: takes the order, so nobody else can pay it meanwhile.
StartCard(a) ==
  /\ attempt[a] = "NONE" /\ (order = "CREATED" \/ (Broken = "order_not_held" /\ order = "APPROVED"))
  /\ order' = "APPROVED" /\ attempt' = [attempt EXCEPT ![a] = "PENDING"] /\ Go(a, "start")
  /\ UNCHANGED <<wallet, intent, news, wire, picture, tries, crashes>>

PayFromWallet ==
  /\ order = "CREATED" /\ order' = "COMPLETED" /\ wallet' = TRUE
  /\ UNCHANGED <<attempt, intent, news, wire, step, picture, tries, crashes>>

\* StateMachine.apply. An ended attempt never changes again. source is "api" or "webhook".
Apply(a, p, source) ==
  LET target == CASE p = "succeeded" -> "CAPTURED"
                  [] p = "canceled" -> "CANCELED"
                  [] p = "declined" -> IF source = "webhook" /\ Broken # "trust_declines" THEN "none" ELSE "DECLINED"
                  [] p = "action" -> "REQUIRES_ACTION"
                  [] OTHER -> "none" IN
  IF attempt[a] \in Ended \/ target = "none" THEN UNCHANGED <<attempt, order>>
  ELSE /\ attempt' = [attempt EXCEPT ![a] = target]
       /\ order' = CASE target = "CAPTURED" -> "COMPLETED"
                     [] target \in {"DECLINED", "CANCELED"} /\ order = "APPROVED" -> "CREATED"
                     [] OTHER -> order

Webhook(n) ==
  /\ n \in news /\ news' = news \ {n}
  /\ Apply(n[1], n[2], "webhook")
  /\ UNCHANGED <<wallet, intent, wire, step, picture, tries, crashes>>

-----------------------------------------------------------------------------
\* The workflow.
Start(a) ==
  /\ step[a] = "start"
  /\ Go(a, IF attempt[a] \in Ended THEN "over" ELSE "create")
  /\ UNCHANGED <<order, attempt, wallet, intent, news, wire, picture, tries, crashes>>

\* Creates the PaymentIntent, or with the same key hears about the one there is. (A replay shows
\* the first answer; the workflow then reads it again, which comes to the same as reading it here.)
Create(a) ==
  /\ step[a] = "create"
  /\ \/ /\ intent[a] = "none"
        /\ \E result \in {"succeeded", "declined", "action"} : Now(a, result) /\ Told(a, result)
        /\ Go(a, "look") /\ UNCHANGED <<wire, tries>>
     \/ /\ intent[a] # "none" /\ Told(a, intent[a]) /\ Go(a, "look") /\ UNCHANGED <<intent, news, wire, tries>>
     \* No answer, and Stripe may hear of it later.
     \/ /\ tries < Tries /\ tries' = tries + 1 /\ wire' = wire \cup {a}
        /\ UNCHANGED <<intent, news, step, picture>>
  /\ UNCHANGED <<order, attempt, wallet, crashes>>

LateCreate(a) ==
  /\ a \in wire /\ wire' = wire \ {a}
  /\ IF intent[a] = "none" THEN \E result \in {"succeeded", "declined", "action"} : Now(a, result) ELSE UNCHANGED <<intent, news>>
  /\ UNCHANGED <<order, attempt, wallet, step, picture, tries, crashes>>

\* A decline is closed at Stripe before core hears of it, so nobody can pay it any more.
Look(a) ==
  /\ step[a] = "look"
  /\ IF picture[a] = "declined" /\ Broken # "leave_declined_open"
     THEN IF intent[a] \in {"declined", "action"}
          THEN Now(a, "canceled") /\ Told(a, "canceled") /\ Go(a, "tell")
          ELSE Told(a, intent[a]) /\ Go(a, "tell") /\ UNCHANGED <<intent, news>>  \* paid or cancelled meanwhile
     ELSE Go(a, "tell") /\ UNCHANGED <<intent, news, picture>>
  /\ UNCHANGED <<order, attempt, wallet, wire, tries, crashes>>

Tell(a) ==
  /\ step[a] = "tell" /\ Apply(a, picture[a], "api") /\ Go(a, "wait")
  /\ UNCHANGED <<wallet, intent, news, wire, picture, tries, crashes>>

\* Reads Stripe again after an event or a while, or gives up on the buyer and cancels.
Wait(a) ==
  /\ step[a] = "wait"
  /\ IF attempt[a] \in Ended THEN Go(a, "over") /\ UNCHANGED <<intent, news, picture>>
     ELSE \/ Told(a, intent[a]) /\ Go(a, "look") /\ UNCHANGED <<intent, news>>
          \/ intent[a] \in {"action", "declined"} /\ Now(a, "canceled") /\ Told(a, "canceled") /\ Go(a, "tell")
  /\ UNCHANGED <<order, attempt, wallet, wire, tries, crashes>>

Lost(a) ==
  /\ step[a] \notin {"none", "start", "over"} /\ crashes < Crashes /\ crashes' = crashes + 1 /\ Go(a, "start")
  /\ UNCHANGED <<order, attempt, wallet, intent, news, wire, picture, tries>>

\* The buyer finishes 3D Secure, or pays a declined PaymentIntent with another card.
Buyer(a) ==
  /\ intent[a] \in {"action", "declined"}
  /\ \E result \in {"succeeded", "declined"} : result # intent[a] /\ Now(a, result)
  /\ UNCHANGED <<order, attempt, wallet, wire, step, picture, tries, crashes>>

Workflow(a) == Start(a) \/ Create(a) \/ Look(a) \/ Tell(a) \/ Wait(a)
Next == \/ PayFromWallet
        \/ \E a \in Attempts : StartCard(a) \/ Workflow(a) \/ LateCreate(a) \/ Lost(a) \/ Buyer(a)
        \/ \E n \in news : Webhook(n)
Spec == Init /\ [][Next]_vars /\ \A a \in Attempts : WF_vars(Workflow(a)) /\ WF_vars(LateCreate(a))

-----------------------------------------------------------------------------
Charged == {a \in Attempts : intent[a] = "succeeded"}
\* Whatever is late, doubled or lost: the buyer pays once.
BuyerPaysOnce == Cardinality(Charged) + (IF wallet THEN 1 ELSE 0) <= 1
\* An order is only paid when the money is there.
PaidIsPaid == order = "COMPLETED" => wallet \/ Charged # {}
CapturedIsCharged == \A a \in Attempts : attempt[a] = "CAPTURED" => intent[a] = "succeeded"
\* Nobody is charged for an order that stays open.
ChargedIsRecorded == \A a \in Attempts : [](intent[a] = "succeeded" => <>(attempt[a] = "CAPTURED"))
=============================================================================
