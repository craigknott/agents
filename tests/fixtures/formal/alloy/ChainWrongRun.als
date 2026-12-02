module ChainWrongRun

sig Node { next: lone Node }

fact Acyclic { no n: Node | n in n.^next }

pred hasLink { some n: Node | some n.next }

assert NoSelfLoop { no n: Node | n.next = n }

check NoSelfLoop for 5 expect 0
run hasLink for 3 expect 0
