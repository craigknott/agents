module Door

sig Item {}

one sig Door { var held: set Item }

fact Start { no Door.held }

fact Step { always (some i: Item | Door.held' = Door.held + i or Door.held' = Door.held) }

assert Monotone { always (Door.held in Door.held') }

pred eventuallyHeld { eventually some Door.held }

check Monotone for 3 but 1..6 steps expect 0
run eventuallyHeld for 3 but 1..6 steps expect 1
