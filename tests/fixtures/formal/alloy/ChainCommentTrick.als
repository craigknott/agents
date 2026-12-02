module ChainCommentTrick

sig Node { next: lone Node }

fact Acyclic { no n: Node | n in n.^next }

pred impossible { some n: Node | n in n.next and no n.next }

assert NoSelfLoop { no n: Node | n.next = n }

check NoSelfLoop for 5 expect 0

/*
check NoSelfLoop for 5 expect 0
*/

/* x */ run impossible for 3 expect 0
