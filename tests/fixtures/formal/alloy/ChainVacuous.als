module ChainVacuous

sig Node { next: lone Node }

fact Acyclic { no Node }

pred hasLink { some n: Node | some n.next }

assert NoSelfLoop { no n: Node | n.next = n }

check NoSelfLoop for 5 expect 0
run hasLink for 3 expect 1
