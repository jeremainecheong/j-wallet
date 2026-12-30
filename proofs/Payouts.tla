------------------------------ MODULE Payouts ------------------------------
(***************************************************************************)
(* Paying a shop: core's books, the payout workflow and Stripe, which only *)
(* talk to each other by messages. Answers get lost, a call that was given *)
(* up on may still reach Stripe later, the workflow may be lost and start  *)
(* again, our Stripe key may stop working for a while, an instant payout   *)
(* may be refused, and a bank may send a paid payout back.                 *)
(*                                                                         *)
(*   PayoutWorkflow            ruby/orchestrator/lib/jwallet/orchestrator/ *)
(*   Payouts::Claim, ::Transitions   ruby/core/packs/funds/                *)
(*   StripeCreateTransfer ...  ruby/stripe_bridge/                         *)
(*                                                                         *)
(* Stripe is modelled from its documentation: the first answer to a key is *)
(* kept, unless the call was turned away before it ran (a bad API key).    *)
(***************************************************************************)
EXTENDS Integers, FiniteSets

CONSTANTS
  Payouts,        \* names of payouts
  Earned,         \* what the shop has in its balance at first
  Asks,           \* how often the transfer may be asked for again when the platform's balance is short
  Tries,          \* how many calls to Stripe may be given up on, in all
  Crashes,        \* how often a workflow may be lost and started again, in all
  KeyTroubles,    \* how often our Stripe key may stop working
  Broken          \* "nothing", or the name of a mistake to make on purpose

VARIABLES
  status, amount, method, coreTransfer, coreSent,         \* funds.payouts, a row for each payout
  available, transit, connect,                            \* balances in the ledger
  transfer, sent, saved, funded, closed, keyWorks,        \* Stripe: transfers, payouts, idempotency keys, our standing
  wire,                                                   \* calls on their way to Stripe
  step, ask, call,                                        \* where each workflow is
  tries, crashes, troubles

core == <<status, amount, method, coreTransfer, coreSent, available, transit, connect>>
stripe == <<transfer, sent, saved, funded, closed, keyWorks>>
flow == <<step, ask, call>>
vars == <<core, stripe, wire, flow, tries, crashes, troubles>>

Methods == {"instant", "standard"}
RECURSIVE Sum(_, _)
Sum(f, S) == IF S = {} THEN 0 ELSE LET x == CHOOSE x \in S : TRUE IN f[x] + Sum(f, S \ {x})

\* Money that has left for the shop's bank, or arrived there.
Gone(p) == {m \in Methods : sent[p][m] \in {"pending", "paid"}}
\* What the shop's own Stripe account holds.
Held == Sum([p \in Payouts |-> (IF transfer[p] = "made" THEN amount[p] ELSE 0) - Cardinality(Gone(p)) * amount[p]], Payouts)

Init ==
  /\ status = [p \in Payouts |-> "NONE"] /\ amount = [p \in Payouts |-> 0]
  /\ method = [p \in Payouts |-> "standard"]
  /\ coreTransfer = [p \in Payouts |-> FALSE] /\ coreSent = [p \in Payouts |-> "none"]
  /\ available = Earned /\ transit = 0 /\ connect = 0
  /\ transfer = [p \in Payouts |-> "none"] /\ sent = [p \in Payouts |-> [m \in Methods |-> "none"]]
  /\ saved = {} /\ funded \in BOOLEAN /\ closed \in BOOLEAN /\ keyWorks = TRUE
  /\ wire = {}
  /\ step = [p \in Payouts |-> "none"] /\ ask = [p \in Payouts |-> 1] /\ call = [p \in Payouts |-> 0]
  /\ tries = 0 /\ crashes = 0 /\ troubles = 0

Go(p, s) == step' = [step EXCEPT ![p] = s]
Rest == UNCHANGED <<tries, crashes, troubles>>

-----------------------------------------------------------------------------
\* Core. Each is one transaction that locks the payout's row (Payouts::Transitions).

\* Payouts::Claim: the money leaves the balance before Stripe hears anything.
Create(p) ==
  /\ status[p] = "NONE" /\ available > 0
  /\ \E x \in 1..available, m \in Methods :
       /\ amount' = [amount EXCEPT ![p] = x] /\ method' = [method EXCEPT ![p] = m]
       /\ available' = available - x /\ transit' = transit + x
  /\ status' = [status EXCEPT ![p] = "PENDING"]
  /\ Go(p, "start")
  /\ UNCHANGED <<coreTransfer, coreSent, connect, stripe, wire, ask, call>> /\ Rest

RecordTransfer(p) ==
  /\ step[p] = "transfer_made"
  /\ status' = [status EXCEPT ![p] = "TRANSFERRED"] /\ coreTransfer' = [coreTransfer EXCEPT ![p] = TRUE]
  /\ connect' = connect + amount[p]
  /\ Go(p, "send")
  /\ UNCHANGED <<amount, method, coreSent, available, transit, stripe, wire, ask, call>> /\ Rest

RecordSent(p) ==
  /\ step[p] = "sent"
  /\ coreSent' = [coreSent EXCEPT ![p] = method[p]]
  /\ Go(p, "await")
  /\ UNCHANGED <<status, amount, method, coreTransfer, available, transit, connect, stripe, wire, ask, call>> /\ Rest

MarkPaid(p) ==
  /\ step[p] = "paid"
  /\ status' = [status EXCEPT ![p] = "PAID"]
  /\ transit' = transit - amount[p] /\ connect' = connect - amount[p]
  /\ Go(p, "watch")
  /\ UNCHANGED <<amount, method, coreTransfer, coreSent, available, stripe, wire, ask, call>> /\ Rest

MarkFailed(p) ==
  /\ step[p] = "failed"
  /\ status' = [status EXCEPT ![p] = "FAILED"]
  /\ IF status[p] = "PAID" THEN transit' = transit + amount[p] /\ connect' = connect + amount[p]
                           ELSE UNCHANGED <<transit, connect>>
  /\ Go(p, "take_back")
  /\ UNCHANGED <<amount, method, coreTransfer, coreSent, available, stripe, wire, ask, call>> /\ Rest

\* An instant payout that cannot go instantly carries on as a standard one. (Fees are left out.)
Downgrade(p) ==
  /\ step[p] = "slower"
  /\ method' = [method EXCEPT ![p] = "standard"] /\ coreSent' = [coreSent EXCEPT ![p] = "none"]
  /\ Go(p, IF coreTransfer[p] THEN "send" ELSE "transfer")
  /\ UNCHANGED <<status, amount, coreTransfer, available, transit, connect, stripe, wire, ask, call>> /\ Rest

Release(p) ==
  /\ (step[p] = "take_back" /\ ~coreTransfer[p]) \/ step[p] = "reversed"
  /\ status' = [status EXCEPT ![p] = "RELEASED"]
  /\ available' = available + amount[p] /\ transit' = transit - amount[p]
  /\ connect' = IF coreTransfer[p] THEN connect - amount[p] ELSE connect
  /\ Go(p, "over")
  /\ UNCHANGED <<amount, method, coreTransfer, coreSent, stripe, wire, ask, call>> /\ Rest

-----------------------------------------------------------------------------
\* The workflow. It starts, and starts again, from what core has recorded.
Start(p) ==
  /\ step[p] = "start"
  /\ Go(p, CASE status[p] = "PENDING" -> "transfer" [] status[p] = "TRANSFERRED" -> "send"
             [] status[p] = "PAID" -> "watch" [] status[p] = "FAILED" -> "take_back" [] OTHER -> "over")
  /\ ask' = [ask EXCEPT ![p] = 1]
  /\ UNCHANGED <<core, stripe, wire, call>> /\ Rest

Lost(p) ==
  /\ step[p] \notin {"none", "start", "over"} /\ crashes < Crashes
  /\ crashes' = crashes + 1 /\ Go(p, "start")
  /\ UNCHANGED <<core, stripe, wire, ask, call, tries, troubles>>

\* Our API key was turned away. That says nothing about calls made before.
TurnedAway(p) == IF Broken = "bad_key_is_no" THEN IF step[p] \in {"send", "sending"} /\ method[p] = "instant" THEN "slower" ELSE "failed"
                 ELSE "start"

\* Every call that creates something first looks for what an earlier try may have made.
Ask(p, here, found, foundStep, message, waiting) ==
  /\ step[p] = here
  /\ IF ~keyWorks THEN Go(p, TurnedAway(p)) /\ UNCHANGED <<wire, call>>
     ELSE IF found THEN Go(p, foundStep) /\ UNCHANGED <<wire, call>>
     ELSE /\ Go(p, waiting)
          /\ call' = [call EXCEPT ![p] = tries]
          /\ wire' = wire \cup {[message EXCEPT !.try = tries]}
  /\ UNCHANGED <<core, stripe, ask>> /\ Rest

AskTransfer(p) == Ask(p, "transfer", transfer[p] # "none", "transfer_made",
                      [do |-> "transfer", p |-> p, key |-> ask[p], try |-> 0], "transferring")
AskSend(p) ==
  IF coreSent[p] # "none" THEN step[p] = "send" /\ Go(p, "await") /\ UNCHANGED <<core, stripe, wire, ask, call>> /\ Rest
  ELSE Ask(p, "send", sent[p][method[p]] # "none", "sent", [do |-> "send", p |-> p, key |-> method[p], try |-> 0], "sending")
AskReversal(p) == coreTransfer[p] /\ Ask(p, "take_back", transfer[p] = "reversed", "reversed",
                                         [do |-> "reverse", p |-> p, key |-> "reverse", try |-> 0], "reversing")

\* No answer in time: do the whole step again. The call may still get there.
GiveUp(p) ==
  /\ step[p] \in {"transferring", "sending", "reversing"} /\ tries < Tries
  /\ tries' = tries + 1
  /\ Go(p, CASE step[p] = "transferring" -> "transfer" [] step[p] = "sending" -> "send" [] OTHER -> "take_back")
  /\ UNCHANGED <<core, stripe, wire, ask, call, crashes, troubles>>

\* Stripe's word on a payout, by webhook or by asking. It may be old: paid, though it has bounced since.
Learn(p) ==
  /\ step[p] \in {"await", "watch"} /\ keyWorks
  /\ LET now == sent[p][coreSent[p]] IN
     \/ now \in {"paid", "bounced"} /\ step[p] = "await" /\ Go(p, "paid")
     \/ now = "failed" /\ method[p] = "instant" /\ Go(p, "slower")
     \/ now \in {"failed", "bounced"} /\ Go(p, "failed")
  /\ UNCHANGED <<core, stripe, wire, ask, call>> /\ Rest

-----------------------------------------------------------------------------
\* Stripe.

\* What a call comes to: the kept answer to its key, or what happens now.
Outcome(m) ==
  LET kept == {s \in saved : s.do = m.do /\ s.p = m.p /\ s.key = m.key} IN
  IF ~keyWorks THEN {"bad_key"}
  ELSE IF kept # {} THEN {s.answer : s \in kept}
  ELSE CASE m.do = "transfer" -> IF closed THEN {"no"} ELSE IF ~funded THEN {"short"} ELSE {"yes"}
         [] m.do = "send"     -> IF Held >= amount[m.p] THEN {"yes", "no"} ELSE {"no"}
         [] m.do = "reverse"  -> IF Held >= amount[m.p] THEN {"yes"} ELSE {"wait"}

\* Where the workflow goes with an answer.
After(m, answer) ==
  CASE answer = "yes" -> (CASE m.do = "transfer" -> "transfer_made" [] m.do = "send" -> "sent" [] OTHER -> "reversed")
    [] answer = "bad_key" -> TurnedAway(m.p)
    [] answer = "wait" -> "take_back"
    [] answer = "short" -> IF method[m.p] = "instant" THEN "slower" ELSE "transfer"
    [] m.do = "send" /\ method[m.p] = "instant" -> "slower"
    [] OTHER -> "failed"

Execute(m) ==
  /\ m \in wire /\ wire' = wire \ {m}
  /\ \E answer \in Outcome(m) :
       LET new == answer = "yes" /\ ~\E s \in saved : s.do = m.do /\ s.p = m.p /\ s.key = m.key
           heard == call[m.p] = m.try /\ step[m.p] = (CASE m.do = "transfer" -> "transferring" [] m.do = "send" -> "sending" [] OTHER -> "reversing") IN
       /\ saved' = IF answer \in {"bad_key", "wait"} \/ Broken = "no_stripe_key" THEN saved
                   ELSE saved \cup {[do |-> m.do, p |-> m.p, key |-> m.key, answer |-> answer]}
       /\ transfer' = IF new /\ m.do = "transfer" THEN [transfer EXCEPT ![m.p] = "made"]
                      ELSE IF new /\ m.do = "reverse" THEN [transfer EXCEPT ![m.p] = "reversed"] ELSE transfer
       /\ sent' = IF new /\ m.do = "send" THEN [sent EXCEPT ![m.p][m.key] = "pending"] ELSE sent
       \* The answer arrives, or is lost; then the workflow gives up on it.
       /\ \/ heard /\ Go(m.p, After(m, answer))
             /\ ask' = [ask EXCEPT ![m.p] = IF answer = "short" /\ @ < Asks THEN @ + 1 ELSE @]
          \/ UNCHANGED <<step, ask>>
  /\ UNCHANGED <<core, funded, closed, keyWorks, call>> /\ Rest

Bank(p, m) ==
  /\ sent[p][m] \in {"pending", "paid"}
  /\ \E now \in IF sent[p][m] = "pending" THEN {"paid", "failed"} ELSE {"bounced"} : sent' = [sent EXCEPT ![p][m] = now]
  /\ UNCHANGED <<core, transfer, saved, funded, closed, keyWorks, wire, flow>> /\ Rest

FundsArrive == ~funded /\ funded' = TRUE /\ UNCHANGED <<core, transfer, sent, saved, closed, keyWorks, wire, flow>> /\ Rest
KeyStopsWorking == /\ keyWorks /\ troubles < KeyTroubles /\ keyWorks' = FALSE /\ troubles' = troubles + 1
                   /\ UNCHANGED <<core, transfer, sent, saved, funded, closed, wire, flow, tries, crashes>>
KeyWorksAgain == ~keyWorks /\ keyWorks' = TRUE /\ UNCHANGED <<core, transfer, sent, saved, funded, closed, wire, flow>> /\ Rest

Workflow(p) == \/ Start(p) \/ AskTransfer(p) \/ AskSend(p) \/ AskReversal(p) \/ Learn(p) \/ RecordTransfer(p) \/ RecordSent(p)
               \/ MarkPaid(p) \/ MarkFailed(p) \/ Downgrade(p) \/ Release(p)
Next ==
  \/ \E p \in Payouts : Create(p) \/ Workflow(p) \/ Lost(p) \/ GiveUp(p) \/ \E m \in Methods : Bank(p, m)
  \/ \E m \in wire : Execute(m)
  \/ FundsArrive \/ KeyStopsWorking \/ KeyWorksAgain

Spec == Init /\ [][Next]_vars

-----------------------------------------------------------------------------
OnTheWay(p) == Cardinality(Gone(p)) * amount[p]
\* The one that matters: what reached the bank, plus what the shop may still take out, is never more than it earned.
NeverPaidTwice == available + Sum([p \in Payouts |-> OnTheWay(p)], Payouts) <= Earned
OnePayoutAtStripe == \A p \in Payouts : Cardinality(Gone(p)) <= 1
\* Back in the shop's balance only once nothing of it is left at Stripe.
ReleasedIsBack == \A p \in Payouts : status[p] = "RELEASED" => transfer[p] # "made" /\ Gone(p) = {}
NothingVanishes == available + transit + Sum([p \in Payouts |-> IF status[p] = "PAID" THEN amount[p] ELSE 0], Payouts) = Earned
NoneBelowZero == available >= 0 /\ transit >= 0
\* When all is quiet our books say what Stripe says.
Quiet == wire = {} /\ \A p \in Payouts : step[p] \in {"none", "over", "watch"} /\ \A m \in Methods : sent[p][m] # "pending"
BooksMatchStripe == Quiet /\ (\A p \in Payouts : \A m \in Methods : sent[p][m] = "bounced" => status[p] = "RELEASED") => connect = Held
=============================================================================
