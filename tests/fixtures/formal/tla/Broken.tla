---- MODULE Broken ----
VARIABLE x
Init == x =
Next == x' = x
Spec == Init /\ [][Next]_x
====
