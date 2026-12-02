---- MODULE Term ----
EXTENDS Naturals
VARIABLE x

Init == x = 0

Next == x < 2 /\ x' = x + 1

Spec == Init /\ [][Next]_x

NeverTwo == x /= 2

NeverThree == x /= 3

NeverStart == x /= 0

NotIncreasing == [][x' <= x]_x

DivAction == [][x' \div 0 = 0]_x

DivInvariant == (1 \div 0) = 0
====
