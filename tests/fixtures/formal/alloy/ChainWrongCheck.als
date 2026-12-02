module ChainWrongCheck

sig Node { next: lone Node }

pred hasLink { some n: Node | some n.next }

assert NoSelfLoop { no n: Node | n.next = n }

check NoSelfLoop for 5 expect 1
run hasLink for 3 expect 1
