------------------------------- MODULE Moves --------------------------------
(* Handing a shop from one database cluster to another, as                    *)
(* Placement::Gate, Switch and Caretaker do it. One step here is one          *)
(* transaction on one cluster: nothing spans the two. Movers and the requests *)
(* that undo a dead switch may stop, sleep and go on between any two steps.   *)
(*                                                                            *)
(* A payment is one more change on the cluster that is open. `books` counts   *)
(* them, so the copy is complete when it has the same number.                 *)
EXTENDS Integers

CONSTANTS Movers, Undoers, MaxVersion, MaxPayments,
          Broken          \* "nothing", or the name of a mistake to make on purpose

Home == "home"
Second == "second"
Clusters == {Home, Second}
Other(c) == IF c = Home THEN Second ELSE Home
None == "none"

VARIABLES
  open,      \* cluster -> does its merchants row say lives_here?
  version,   \* cluster -> placement.gates.version
  movingTo,  \* cluster -> placement.gates.moving_to
  books,     \* cluster -> payments in its books
  through,   \* cluster -> payments it has copied (placement.copies), or -1 when it is no copy
  turn,      \* cluster -> how often it began to be a copy. In the database that is the moment
             \*            it began, a timestamp no other copy has
  paid,      \* payments that were ever accepted
  mover,     \* mover -> [step, from, to, v]
  follower,  \* mover -> [to, saved]: its feed into `to`, that last saved `saved`
  undoer     \* undoer -> [step, from, to, v]

vars == <<open, version, movingTo, books, through, turn, paid, mover, follower, undoer>>

Idle == [step |-> "idle", from |-> None, to |-> None, v |-> 0]
NoFeed == [to |-> None, saved |-> 0, seen |-> 0, turn |-> 0]

Init ==
  /\ open = [c \in Clusters |-> c = Home]
  /\ version = [c \in Clusters |-> 0]
  /\ movingTo = [c \in Clusters |-> None]
  /\ books = [c \in Clusters |-> 0]
  /\ through = [c \in Clusters |-> IF c = Second THEN 0 ELSE -1]
  /\ turn = [c \in Clusters |-> 0]
  /\ paid = 0
  /\ mover = [m \in Movers |-> Idle]
  /\ follower = [m \in Movers |-> NoFeed]
  /\ undoer = [u \in Undoers |-> Idle]

Max(a, b) == IF a > b THEN a ELSE b

Pay(c) ==
  /\ open[c] /\ paid < MaxPayments
  /\ paid' = paid + 1
  /\ books' = [books EXCEPT ![c] = @ + 1]
  /\ UNCHANGED <<turn, open, version, movingTo, through, mover, follower, undoer>>

(* A mover starts its feed from the open side into the copy.                  *)
Follow(m) ==
  \E from \in Clusters :
    LET to == Other(from) IN
    /\ mover[m].step = "idle" /\ open[from] /\ through[to] >= 0
    /\ follower' = [follower EXCEPT ![m] = [to |-> to, saved |-> through[to], seen |-> books[from], turn |-> turn[to]]]
    /\ UNCHANGED <<turn, open, version, movingTo, books, through, paid, mover, undoer>>

(* The feed delivers what is in the source's books by now.                    *)
Hear(m) ==
  LET f == follower[m] IN
  /\ f.to # None /\ f.seen # books[Other(f.to)]
  /\ follower' = [follower EXCEPT ![m].seen = books[Other(f.to)]]
  /\ UNCHANGED <<turn, open, version, movingTo, books, through, paid, mover, undoer>>

(* Copy.apply: only when the copy still stands where this follower left it.   *)
(* It writes what it heard, however long ago that was.                        *)
Apply(m) ==
  LET f == follower[m] IN
  /\ f.to # None
  /\ IF through[f.to] = f.saved /\ turn[f.to] = f.turn
     THEN /\ books' = [books EXCEPT ![f.to] = f.seen]
          /\ through' = [through EXCEPT ![f.to] = f.seen]
          /\ follower' = [follower EXCEPT ![m].saved = f.seen]
     ELSE /\ follower' = [follower EXCEPT ![m] = NoFeed]
          /\ UNCHANGED <<books, through>>
  /\ UNCHANGED <<turn, open, version, movingTo, paid, mover, undoer>>

(* Gate.next_version reads both sides, and Caretaker which one is open.       *)
Plan(m) ==
  \E from \in Clusters :
    LET v == Max(version[Home], version[Second]) + 1 IN
    /\ mover[m].step = "idle" /\ open[from] /\ v <= MaxVersion
    /\ follower[m].to = Other(from)
    /\ mover' = [mover EXCEPT ![m] = [step |-> "close", from |-> from, to |-> Other(from), v |-> v]]
    /\ UNCHANGED <<turn, open, version, movingTo, books, through, paid, follower, undoer>>

Close(m) ==
  LET s == mover[m] IN
  /\ s.step = "close"
  /\ IF open[s.from] /\ version[s.from] < s.v
     THEN /\ open' = [open EXCEPT ![s.from] = FALSE]
          /\ version' = [version EXCEPT ![s.from] = s.v]
          /\ movingTo' = [movingTo EXCEPT ![s.from] = s.to]
          /\ through' = [through EXCEPT ![s.from] = books[s.from]]
          /\ turn' = [turn EXCEPT ![s.from] = @ + 1]
          /\ mover' = [mover EXCEPT ![m].step = "drain"]
     ELSE /\ mover' = [mover EXCEPT ![m] = Idle]
          /\ UNCHANGED <<open, version, movingTo, through, turn>>
  /\ UNCHANGED <<books, paid, follower, undoer>>

(* Switch goes on when its own feed has everything up to the closing moment   *)
(* and has written it. Whatever it reads of the two books after that agrees.  *)
Drained(m) ==
  LET s == mover[m] IN
  /\ s.step = "drain" /\ follower[m].to = s.to
  /\ Broken = "not_waiting" \/ (follower[m].saved = books[s.from] /\ books[s.to] = books[s.from])
  /\ mover' = [mover EXCEPT ![m].step = "open"]
  /\ UNCHANGED <<turn, open, version, movingTo, books, through, paid, follower, undoer>>

Open(m) ==
  LET s == mover[m] IN
  /\ s.step = "open"
  /\ mover' = [mover EXCEPT ![m] = Idle]
  /\ IF version[s.to] < s.v
     THEN /\ open' = [open EXCEPT ![s.to] = TRUE]
          /\ version' = [version EXCEPT ![s.to] = s.v]
          /\ movingTo' = [movingTo EXCEPT ![s.to] = None]
          /\ through' = IF Broken # "copy_goes_on" THEN [through EXCEPT ![s.to] = -1] ELSE through
     ELSE UNCHANGED <<open, version, movingTo, through>>
  /\ UNCHANGED <<turn, books, paid, follower, undoer>>

(* Killed and started again: whatever it knew is gone.                        *)
Die(m) ==
  /\ mover[m].step # "idle" \/ follower[m].to # None
  /\ mover' = [mover EXCEPT ![m] = Idle]
  /\ follower' = [follower EXCEPT ![m] = NoFeed]
  /\ UNCHANGED <<turn, open, version, movingTo, books, through, paid, undoer>>

(* Gate.undo, by any request that waited too long: look, burn, reopen.        *)
Look(u) ==
  \E from \in Clusters :
    /\ undoer[u].step = "idle"
    /\ \A c \in Clusters : ~open[c]
    /\ movingTo[from] # None
    /\ movingTo[Other(from)] # None => version[from] >= version[Other(from)]
    /\ undoer' = [undoer EXCEPT ![u] = [step |-> "burn", from |-> from, to |-> movingTo[from], v |-> version[from]]]
    /\ UNCHANGED <<turn, open, version, movingTo, books, through, paid, mover, follower>>

Burn(u) ==
  LET s == undoer[u] IN
  /\ s.step = "burn"
  /\ IF Broken = "number_not_used_up"
     THEN undoer' = [undoer EXCEPT ![u].step = "reopen"] /\ UNCHANGED <<version, movingTo>>
     ELSE IF version[s.to] < s.v
     THEN /\ version' = [version EXCEPT ![s.to] = s.v]
          /\ movingTo' = [movingTo EXCEPT ![s.to] = None]
          /\ undoer' = [undoer EXCEPT ![u].step = "reopen"]
     ELSE /\ undoer' = IF ~open[s.to] /\ version[s.to] = s.v
                       THEN [undoer EXCEPT ![u].step = "reopen"] ELSE [undoer EXCEPT ![u] = Idle]
          /\ UNCHANGED <<version, movingTo>>
  /\ UNCHANGED <<turn, open, books, through, paid, mover, follower>>

Reopen(u) ==
  LET s == undoer[u] IN
  /\ s.step = "reopen"
  /\ undoer' = [undoer EXCEPT ![u] = Idle]
  /\ IF version[s.from] = s.v
     THEN /\ version' = [version EXCEPT ![s.from] = s.v + 1]
          /\ movingTo' = [movingTo EXCEPT ![s.from] = None]
          /\ open' = [open EXCEPT ![s.from] = TRUE]
          /\ through' = IF Broken # "copy_goes_on" THEN [through EXCEPT ![s.from] = -1] ELSE through
     ELSE UNCHANGED <<open, version, movingTo, through>>
  /\ UNCHANGED <<books, turn, paid, mover, follower>>

Undoing == \E u \in Undoers : Look(u) \/ Burn(u) \/ Reopen(u)
Next ==
  \/ \E c \in Clusters : Pay(c)
  \/ \E m \in Movers : Follow(m) \/ Hear(m) \/ Apply(m) \/ Plan(m) \/ Close(m) \/ Drained(m) \/ Open(m) \/ Die(m)
  \/ Undoing

Spec == Init /\ [][Next]_vars /\ WF_vars(Undoing)

-----------------------------------------------------------------------------
(* Never two sides that take money.                                           *)
OneOpen == ~(open[Home] /\ open[Second])

(* The side that takes money has every payment ever made, each once.          *)
NothingLost == \A c \in Clusters : open[c] => books[c] = paid

(* A closed shop opens again, even if every mover is dead: requests see to it.*)
OpensAgain == (\A c \in Clusters : ~open[c]) ~> (\E c \in Clusters : open[c])
=============================================================================
