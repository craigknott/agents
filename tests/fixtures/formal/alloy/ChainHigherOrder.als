module ChainHigherOrder

sig Node { next: lone Node }

pred allSubsets { all s: set Node | some t: set Node | t = s }

assert NoSelfLoop { no n: Node | n.next = n }

run allSubsets for 3 expect 1
check NoSelfLoop for 5 expect 0
