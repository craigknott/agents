module ChainStrings

sig Node { next: lone Node }

fact Acyclic { no n: Node | n in n.^next }

assert NoSelfLoop { no n: Node | n.next = n }

pred labelled { "a//b -- c /* d" = "a//b -- c /* d" and some n: Node | some n.next }

check NoSelfLoop for 5 expect 0
run labelled for 3 expect 1
