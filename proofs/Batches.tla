------------------------------ MODULE Batches ------------------------------
(***************************************************************************)
(* Payments in batches: many requests share one transaction (flat          *)
(* combining and group commit). Several leaders do so at the same time, in *)
(* several processes, while unusual payments go one by one beside them,    *)
(* also with the same key, for the same order, from the same wallet.       *)
(*                                                                         *)
(* A leader takes what waits, reads the books, decides everybody's answer  *)
(* in memory with a running balance, writes it all at once, and tells them *)
(* only when the commit is confirmed. Between its reading and its commit   *)
(* anything may happen. The commit goes through only if what was read is   *)
(* still so, which is what row locks, the primary key on idempotency keys  *)
(* and SERIALIZABLE give together. Requests.tla has the one by one path.   *)
(*                                                                         *)
(* A batch the database will not take is cut in halves. Each half is a     *)
(* transaction of its own that reads everything anew, and the answers of   *)
(* the first are kept back until the last is done. One that fails alone    *)
(* goes one by one. In core: GroupCommit.in_halves and PaymentGroup.       *)
(***************************************************************************)
EXTENDS Integers, Sequences, FiniteSets, TLC

CONSTANTS
  Wallets, Shop, Requests, Leaders,
  What,           \* [Requests -> [from, to, amount, order]]; order "none" for a transfer
  Start,          \* what each wallet holds at first
  Copies,         \* how many times one request may be sent
  Size,           \* the most requests in one batch
  Troubles,       \* how many commits may end without word, and leaders may die, in all
  Broken          \* "nothing", or the name of a mistake to make on purpose

VARIABLES
  balance, key, effects,      \* the books
  waiting,                    \* [Requests -> copies that wait in core]
  sent, told,
  refusing,                   \* one by one path: copies between its two transactions
  leader,                     \* [Leaders -> [batch, b, k, paid, later, kept, stale]]: whom it answers, what it read,
                              \* the halves that come after this one, the answers of those before
  troubles

vars == <<balance, key, effects, waiting, sent, told, refusing, leader, troubles>>

Accounts == Wallets \cup {Shop}
Orders == {What[r].order : r \in Requests} \ {"none"}
RECURSIVE Sum(_, _)
Sum(f, S) == IF S = {} THEN 0 ELSE LET x == CHOOSE x \in S : TRUE IN f[x] + Sum(f, S \ {x})

PaidOrders == {What[r].order : r \in {q \in Requests : effects[q] > 0}} \ {"none"}
Books == [b |-> balance, k |-> key, paid |-> PaidOrders]
Idle == [batch |-> <<>>, b |-> [a \in Accounts |-> 0], k |-> [r \in Requests |-> "unused"], paid |-> {},
         later |-> <<>>, kept |-> [r \in Requests |-> {}], stale |-> FALSE]
Reading(l, batch) == [leader[l] EXCEPT !.batch = batch, !.b = balance, !.k = key, !.paid = PaidOrders]

Moved(r, b) == [b EXCEPT ![What[r].from] = @ - What[r].amount, ![What[r].to] = @ + What[r].amount]
Can(r, b, paid) == b[What[r].from] >= What[r].amount /\ What[r].order \notin paid

\* Everybody's answer, one after another, each seeing what those before it left.
RECURSIVE Decide(_, _)
Decide(batch, s) ==
  IF batch = <<>> THEN s ELSE
  LET r == Head(batch)
      known == s.k[r] # "unused"
      ok == Can(r, IF Broken = "same_balance_for_all" THEN s.first ELSE s.b, s.paid) IN
  Decide(Tail(batch),
    IF known THEN [s EXCEPT !.say = Append(@, IF s.k[r] = "done" THEN "yes" ELSE "no")]
    ELSE IF ok THEN [s EXCEPT !.say = Append(@, "yes"), !.moves = Append(@, r), !.b = Moved(r, @),
                              !.paid = @ \cup ({What[r].order} \ {"none"}),
                              !.k = IF Broken = "same_key_in_batch" THEN @ ELSE [@ EXCEPT ![r] = "done"]]
    ELSE [s EXCEPT !.say = Append(@, "no"), !.k = [@ EXCEPT ![r] = "refused"]])
\* With the mistake "keys_read_early" wallets are read under their locks at the end, but keys were looked up before.
Read(l) == IF Broken = "keys_read_early" THEN [Books EXCEPT !.k = leader[l].k]
           ELSE [b |-> leader[l].b, k |-> leader[l].k, paid |-> leader[l].paid]
Outcome(l) == LET read == Read(l) IN
  Decide(leader[l].batch, [b |-> read.b, first |-> read.b, k |-> read.k, paid |-> read.paid, say |-> <<>>, moves |-> <<>>])

Init ==
  /\ balance = [a \in Accounts |-> IF a \in Wallets THEN Start[a] ELSE 0]
  /\ key = [r \in Requests |-> "unused"] /\ effects = [r \in Requests |-> 0]
  /\ waiting = [r \in Requests |-> 0] /\ sent = [r \in Requests |-> 0]
  /\ told = [r \in Requests |-> {}] /\ refusing = [r \in Requests |-> 0]
  /\ leader = [l \in Leaders |-> Idle] /\ troubles = 0

Send(r) ==
  /\ told[r] = {} /\ sent[r] < Copies
  /\ sent' = [sent EXCEPT ![r] = @ + 1] /\ waiting' = [waiting EXCEPT ![r] = @ + 1]
  /\ UNCHANGED <<balance, key, effects, told, refusing, leader, troubles>>

Times(batch, r) == Cardinality({i \in DOMAIN batch : batch[i] = r})
Batches == UNION {[1..n -> Requests] : n \in 1..Size}
Answers(batch, say) == [r \in Requests |-> {say[i] : i \in {j \in DOMAIN batch : batch[j] = r}}]
TellAll(answers) == told' = [r \in Requests |-> told[r] \cup answers[r]]
Tell(batch, say) == TellAll(Answers(batch, say))

Gather(l) ==
  /\ leader[l] = Idle
  /\ \E batch \in Batches :
       /\ \A r \in Requests : Times(batch, r) <= waiting[r]
       /\ waiting' = [r \in Requests |-> waiting[r] - Times(batch, r)]
       /\ leader' = [leader EXCEPT ![l] = Reading(l, batch)]
  /\ UNCHANGED <<balance, key, effects, sent, told, refusing, troubles>>

Mine(l) == {leader[l].batch[i] : i \in DOMAIN leader[l].batch}
Touched(l) == {What[r].from : r \in Mine(l)}
\* What this leader read and relied on is still so.
StillSo(l) == Broken = "keys_read_early" \/ leader[l].stale \/
  /\ \A w \in Touched(l) : leader[l].b[w] = balance[w]
  /\ \A r \in Mine(l) : leader[l].k[r] = key[r]
  /\ \A r \in Mine(l) : What[r].order \in leader[l].paid <=> What[r].order \in PaidOrders

Write(l) ==
  LET o == Outcome(l) IN
  /\ balance' = [x \in Accounts |-> balance[x] + o.b[x] - Read(l).b[x]]
  /\ key' = [r \in Requests |-> IF r \notin Mine(l) THEN key[r] ELSE
               IF Broken = "same_key_in_batch" /\ Times(o.moves, r) > 0 THEN "done" ELSE o.k[r]]
  /\ effects' = [r \in Requests |-> effects[r] + Times(o.moves, r)]

\* This half is done: on to the next, which reads the books as they are now, or tell everybody if it was the last.
Onwards(l, kept, now) ==
  IF leader[l].later = <<>> THEN TellAll(kept) /\ leader' = [leader EXCEPT ![l] = Idle]
  ELSE LET next == [leader[l] EXCEPT !.batch = Head(leader[l].later), !.later = Tail(@), !.kept = kept] IN
       /\ UNCHANGED told
       /\ leader' = [leader EXCEPT ![l] = IF @.stale THEN next ELSE [next EXCEPT !.b = now.b, !.k = now.k, !.paid = now.paid]]
Kept(l, answers) == [r \in Requests |-> leader[l].kept[r] \cup answers[r]]
BooksNext == [b |-> balance', k |-> key', paid |-> {What[r].order : r \in {q \in Requests : effects'[q] > 0}} \ {"none"}]

Commit(l) ==
  /\ leader[l] # Idle /\ StillSo(l)
  /\ Write(l) /\ Onwards(l, Kept(l, Answers(leader[l].batch, Outcome(l).say)), BooksNext)
  /\ UNCHANGED <<waiting, sent, refusing, troubles>>

\* The commit went through, but the leader did not hear of it. Either it reads again and finds its own keys, or the
\* connection is gone and nobody gets an answer, not even an earlier half. With the mistake "unsure_is_no" they are
\* told no instead.
CommitUnheard(l) ==
  /\ leader[l] # Idle /\ StillSo(l) /\ troubles < Troubles
  /\ Write(l) /\ troubles' = troubles + 1
  /\ \/ /\ IF Broken = "unsure_is_no" THEN Tell(leader[l].batch, [i \in DOMAIN leader[l].batch |-> "no"]) ELSE UNCHANGED told
        /\ leader' = [leader EXCEPT ![l] = Idle]
     \/ /\ UNCHANGED told
        /\ leader' = [leader EXCEPT ![l] = [@ EXCEPT !.b = BooksNext.b, !.k = BooksNext.k, !.paid = BooksNext.paid]]
  /\ UNCHANGED <<waiting, sent, refusing>>

\* Somebody else was faster: nothing was written. Read again with everybody.
Again(l) ==
  /\ leader[l] # Idle /\ ~StillSo(l)
  /\ leader' = [leader EXCEPT ![l] = Reading(l, @.batch)]
  /\ UNCHANGED <<balance, key, effects, waiting, sent, told, refusing, troubles>>

\* The database will not take this batch, because somebody was faster or for one request's fault: nothing was written.
\* Go on with the first half, and then the second. One that fails alone goes back, to be done one by one. With the
\* mistake "halves_read_once" each half goes by what was read for the whole batch.
Halve(l) ==
  /\ leader[l] # Idle
  /\ IF StillSo(l) THEN troubles < Troubles /\ troubles' = troubles + 1 ELSE UNCHANGED troubles
  /\ LET batch == leader[l].batch
         n == (Len(batch) + 1) \div 2
         rest == <<SubSeq(batch, n + 1, Len(batch))>> \o leader[l].later IN
     IF Len(batch) > 1
     THEN /\ leader' = [leader EXCEPT ![l] =
               IF Broken = "halves_read_once" THEN [@ EXCEPT !.batch = SubSeq(batch, 1, n), !.later = rest, !.stale = TRUE]
               ELSE [Reading(l, SubSeq(batch, 1, n)) EXCEPT !.later = rest]]
          /\ UNCHANGED <<waiting, told>>
     ELSE waiting' = [waiting EXCEPT ![batch[1]] = @ + 1] /\ Onwards(l, leader[l].kept, Books)
  /\ UNCHANGED <<balance, key, effects, sent, refusing>>

\* The mistake of answering before the commit is confirmed.
TellEarly(l) ==
  /\ Broken = "early_yes" /\ leader[l] # Idle /\ Tell(leader[l].batch, Outcome(l).say)
  /\ UNCHANGED <<balance, key, effects, waiting, sent, refusing, leader, troubles>>

Die(l) ==
  /\ leader[l] # Idle /\ troubles < Troubles /\ troubles' = troubles + 1
  /\ leader' = [leader EXCEPT ![l] = Idle]
  \* With the mistake "all_failed", when a later half fails the first is told that nothing happened either.
  /\ IF Broken = "all_failed" THEN TellAll([r \in Requests |-> IF leader[l].kept[r] = {} THEN {} ELSE {"no"}])
     ELSE UNCHANGED told
  /\ UNCHANGED <<balance, key, effects, waiting, sent, refusing>>

\* The one by one path, as in Requests.tla: its own transaction, and a second one to store a refusal.
Alone(r) ==
  /\ waiting[r] > 0 /\ waiting' = [waiting EXCEPT ![r] = @ - 1]
  /\ IF key[r] # "unused" THEN
       Tell(<<r>>, <<IF key[r] = "done" THEN "yes" ELSE "no">>) /\ UNCHANGED <<balance, key, effects, refusing>>
     ELSE IF Can(r, balance, PaidOrders) THEN
       /\ balance' = Moved(r, balance) /\ key' = [key EXCEPT ![r] = "done"]
       /\ effects' = [effects EXCEPT ![r] = @ + 1] /\ Tell(<<r>>, <<"yes">>) /\ UNCHANGED refusing
     ELSE refusing' = [refusing EXCEPT ![r] = @ + 1] /\ UNCHANGED <<balance, key, effects, told>>
  /\ UNCHANGED <<sent, leader, troubles>>

Refuse(r) ==
  /\ refusing[r] > 0 /\ refusing' = [refusing EXCEPT ![r] = @ - 1]
  /\ IF key[r] = "unused"
     THEN key' = [key EXCEPT ![r] = "refused"] /\ Tell(<<r>>, <<"no">>) /\ UNCHANGED waiting
     ELSE waiting' = [waiting EXCEPT ![r] = @ + 1] /\ UNCHANGED <<key, told>>
  /\ UNCHANGED <<balance, effects, sent, leader, troubles>>

Next == \/ \E r \in Requests : Send(r) \/ Alone(r) \/ Refuse(r)
        \/ \E l \in Leaders : Gather(l) \/ Commit(l) \/ CommitUnheard(l) \/ Again(l) \/ Halve(l) \/ TellEarly(l) \/ Die(l)
Spec == Init /\ [][Next]_vars

-----------------------------------------------------------------------------
NoMoneyMadeOrLost == Sum(balance, Accounts) = Sum(Start, Wallets)
NoWalletBelowZero == \A w \in Wallets : balance[w] >= 0
MovedAtMostOnce   == \A r \in Requests : effects[r] <= 1
YesIsTrue         == \A r \in Requests : "yes" \in told[r] => effects[r] = 1
NoIsFinal         == \A r \in Requests : "no" \in told[r] => effects[r] = 0
PaidOnce          == \A o \in Orders : Sum(effects, {r \in Requests : What[r].order = o}) <= 1

LeadersAlike == Permutations(Leaders)

\* A small world: p1 and p2 want the same order, and wallet a cannot pay for both p1 and p3.
CONSTANTS a, b, shop, p1, p2, p3, l1, l2
MCWhat == [r \in Requests |->
  CASE r = p1 -> [from |-> a, to |-> shop, amount |-> 2, order |-> "first"]
    [] r = p2 -> [from |-> b, to |-> shop, amount |-> 2, order |-> "first"]
    [] r = p3 -> [from |-> a, to |-> b, amount |-> 1, order |-> "none"]]
MCStart == [w \in Wallets |-> 2]
=============================================================================
