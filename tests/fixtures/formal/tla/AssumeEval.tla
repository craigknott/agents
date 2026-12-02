---- MODULE AssumeEval ----
EXTENDS Naturals
VARIABLE x
ASSUME (1 \div 0) = 0
Init == x = 0
Next == x' = x
Spec == Init /\ [][Next]_x
====
