---- MODULE Lock ----
EXTENDS TLC
CONSTANTS Procs, NoOwner
VARIABLES pc, owner
vars == <<pc, owner>>

TypeOK == /\ pc \in [Procs -> {"idle", "wait", "crit"}]
          /\ owner \in Procs \cup {NoOwner}

Init == /\ pc = [p \in Procs |-> "idle"]
        /\ owner = NoOwner

Request(p) == /\ pc[p] = "idle"
              /\ pc' = [pc EXCEPT ![p] = "wait"]
              /\ UNCHANGED owner

Acquire(p) == /\ pc[p] = "wait"
              /\ owner = NoOwner
              /\ owner' = p
              /\ pc' = [pc EXCEPT ![p] = "crit"]

Release(p) == /\ pc[p] = "crit"
              /\ owner' = NoOwner
              /\ pc' = [pc EXCEPT ![p] = "idle"]

Next == \E p \in Procs : Request(p) \/ Acquire(p) \/ Release(p)

Fairness == \A p \in Procs : SF_vars(Acquire(p)) /\ WF_vars(Release(p))

Spec == Init /\ [][Next]_vars /\ Fairness

MutualExclusion == \A p, q \in Procs : (pc[p] = "crit" /\ pc[q] = "crit") => p = q

EventuallyServed == \A p \in Procs : pc[p] = "wait" ~> pc[p] = "crit"

NobodyCritical == \A p \in Procs : pc[p] /= "crit"

Perms == Permutations(Procs)
====
