module ChainQuotedExpect

sig Node { next: lone Node }

fact Acyclic { no n: Node | n in n.^next }

pred hasLink { some n: Node | some n.next }

check { "expect 0" = "expect 0" } for 3
run hasLink for 3 expect 1
