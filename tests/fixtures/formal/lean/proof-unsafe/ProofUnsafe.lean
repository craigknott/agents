def sumTo : Nat → Nat
  | 0 => 0
  | n + 1 => sumTo n + (n + 1)

def sumToFast (n : Nat) : Nat := n * (n + 1) / 2

@[implemented_by sumToFast] def sumToCompiled (n : Nat) : Nat := sumTo n

theorem sumTo_zero : sumTo 0 = 0 := by decide

#print axioms sumTo_zero
